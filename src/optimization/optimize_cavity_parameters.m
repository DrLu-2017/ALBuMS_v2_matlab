function [lifetime, constraints_violated] = touschek_lifetime_objective(...
    beam, ring, cavities, optimization_params)
% TOUSCHEK_LIFETIME_OBJECTIVE - Compute Touschek lifetime for optimization
%
% Touschek scattering is the main beam loss mechanism in 4th gen light sources
% Lifetime depends on: momentum acceptance, RF bucket, beam parameters
%
% INPUTS:
%   beam: BeamParameters object
%   ring: RingParameters object
%   cavities: Array of RFCavity objects
%   optimization_params: Struct with parameters to optimize
%       .V_main: Main cavity voltage [V]
%       .V_hc: Harmonic cavity voltage [V]
%       .detune_hc: Harmonic cavity detuning [Hz]
%       .phi_s: Synchronous phase [rad]
%
% OUTPUTS:
%   lifetime: Touschek lifetime [hours]
%   constraints_violated: Number of constraints exceeded
%
% REFERENCES:
% [1] Wiedemann, H. Particle Accelerator Physics, 3rd ed.
% [2] Piwinski, A. Proceedings, 9th International Conference (1977)
% [3] Chao, A.W. Physics of Collective Beam Instabilities (1993)

    e = 1.602176634e-19;  % Elementary charge [C]
    c = 299792458;         % Speed of light [m/s]
    r_e = 2.8179403262e-15; % Classical electron radius [m]

    %% Extract optimization parameters
    V_main = optimization_params.V_main;
    detune_hc = optimization_params.detune_hc;

    % Find cavities
    main_cavity_idx = 1;  % Assume first is main
    hc_cavity_idx = 2;    % Assume second is harmonic

    if length(cavities) >= hc_cavity_idx
        cavities(hc_cavity_idx).detuning = detune_hc;
        cavities(hc_cavity_idx).compute_tuning_angle();
    end

    cavities(main_cavity_idx).V_rf = V_main;
    cavities(main_cavity_idx).phi_s = asin(ring.U0 / (e * V_main));

    %% Compute momentum acceptance
    % Δp/p = sqrt(2 * U0 / (pi * h * alpha_c * E0 * sum(V_rf*sin(phi_s))))

    V_total = 0;
    for c_idx = 1:length(cavities)
        V_total = V_total + cavities(c_idx).V_rf * sin(cavities(c_idx).phi_s);
    end

    if V_total <= 0
        lifetime = 0;  % Invalid configuration
        constraints_violated = 10;
        return;
    end

    h = cavities(main_cavity_idx).h;
    delta_p_over_p = sqrt(2 * ring.U0 / (pi * h * ring.alpha_c * beam.E0 * e * V_total));

    %% Compute bunch volume in phase space
    % Resolve Haïssinski to get actual bunch profile
    opts = struct('max_iter', 50, 'verbose', false, 'damp_factor', 0.7);

    try
        [lambda, ~, z_grid, converged, ~] = haissinski_solver_enhanced(...
            beam, ring, cavities, [], opts);

        if ~converged
            % Penalty for non-convergence
            lifetime = 0;
            constraints_violated = 5;
            return;
        end

        % Compute RMS bunch parameters
        [sigma_z, sigma_delta, ~] = compute_bunch_params(z_grid, lambda{1});

    catch
        lifetime = 0;
        constraints_violated = 10;
        return;
    end

    %% Touschek lifetime formula (simplified)
    % tau_Touschek = (8*pi / C_gamma) * (E/e)^3 / (r_e^2 * c * I * rho^2) * ...
    %                  f(delta_p/p, sigma_delta) * (momentum_acceptance_factor)

    % Touschek constant
    C_gamma = 8.85e-5;  % [m/GeV^3]
    E_GeV = beam.E0 / 1e9;
    rho = ring.circumference / (2*pi);

    % Form factor for Touschek scattering
    % Depends on acceptance and energy spread ratio
    if delta_p_over_p > 0
        acceptance_ratio = delta_p_over_p / beam.sigma_delta0;

        % Approximate form factor (more accurate would need integration)
        if acceptance_ratio > 10
            form_factor = 0.9;  % Good acceptance
        elseif acceptance_ratio > 3
            form_factor = 0.7;
        else
            form_factor = 0.3;  % Poor acceptance
        end
    else
        form_factor = 0;
    end

    % Base lifetime (simplified Piwinski formula)
    N_filled = sum(beam.fill_pattern);
    I_bunch = beam.I0 / N_filled;

    tau_hours_base = (8*pi / C_gamma) * (E_GeV^3) / ...
        (r_e^2 * c * I_bunch * rho^2) * form_factor;

    lifetime = tau_hours_base / 3600;  % Convert to hours

    %% Check constraints
    constraints_violated = 0;

    % Constraint 1: Robinson stability
    if length(cavities) >= 2
        scan_quick = struct('I_scan', [beam.I0], 'detune_scan', detune_hc);

        try
            results = robinson_instability_analyzer(beam, ring, cavities(2), scan_quick);
            if results.omega_i_D(1) > 0 || results.omega_i_S(1) > 0
                constraints_violated = constraints_violated + 1;
            end
        catch
            constraints_violated = constraints_violated + 1;
        end
    end

    % Constraint 2: PTBL stability
    try
        ptbl_opts = struct('I_scan', beam.I0, 'method', 'convergence', 'verbose', false);
        [unstable, ~, ~, ~] = ptbl_instability_predictor(...
            beam, ring, cavities, beam.fill_pattern, ptbl_opts);
        if unstable(1)
            constraints_violated = constraints_violated + 1;
        end
    catch
        constraints_violated = constraints_violated + 1;
    end

    % Constraint 3: Voltage limits
    if V_main > 2e6  % 2 MV max
        constraints_violated = constraints_violated + 1;
    end

    % Constraint 4: Momentum acceptance
    if delta_p_over_p < beam.sigma_delta0 * 3  % Should be > 3*sigma_delta
        constraints_violated = constraints_violated + 1;
    end

    % Constraint 5: Bunch lengthening reasonable
    bunch_lengthening_factor = sigma_z / beam.sigma_z0;
    if bunch_lengthening_factor > 5 || bunch_lengthening_factor < 1.1
        constraints_violated = constraints_violated + 1;
    end
end

function [optimized_params, max_lifetime, optimization_history] = ...
    optimize_cavity_parameters(beam, ring, cavities, optimization_bounds)
% OPTIMIZE_CAVITY_PARAMETERS - Find optimal cavity settings for maximum lifetime
%
% Uses constrained optimization to find HC detuning and voltage that maximize
% Touschek lifetime while maintaining beam stability
%
% INPUTS:
%   beam: BeamParameters object
%   ring: RingParameters object
%   cavities: Array of RFCavity objects
%   optimization_bounds: Struct with bounds
%       .V_main: [min, max] for main cavity voltage
%       .detune_hc: [min, max] for HC detuning
%       .main_idx: Index of main cavity (default: 1)
%       .hc_idx: Index of HC cavity (default: 2)
%
% OUTPUTS:
%   optimized_params: Optimal parameter values
%   max_lifetime: Maximum lifetime achieved [hours]
%   optimization_history: Optimization details
%
% REFERENCES:
% [1] Gamelin et al., HarmonLIP 2024

    if nargin < 4
        optimization_bounds = struct();
    end

    % Default bounds
    if ~isfield(optimization_bounds, 'V_main')
        optimization_bounds.V_main = [1.2e6, 2.0e6];
    end
    if ~isfield(optimization_bounds, 'detune_hc')
        optimization_bounds.detune_hc = [0, 200e3];
    end
    if ~isfield(optimization_bounds, 'main_idx')
        optimization_bounds.main_idx = 1;
    end
    if ~isfield(optimization_bounds, 'hc_idx')
        optimization_bounds.hc_idx = 2;
    end

    fprintf('\n===== CAVITY PARAMETER OPTIMIZATION =====\n');
    fprintf('Optimizing for maximum Touschek lifetime...\n\n');

    % Objective function wrapper
    objective = @(x) -touschek_lifetime_objective(...
        beam, ring, cavities, struct('V_main', x(1), 'detune_hc', x(2)));

    % Initial guess (midpoint)
    x0 = [mean(optimization_bounds.V_main), ...
          mean(optimization_bounds.detune_hc)];

    % Lower and upper bounds
    lb = [optimization_bounds.V_main(1), optimization_bounds.detune_hc(1)];
    ub = [optimization_bounds.V_main(2), optimization_bounds.detune_hc(2)];

    % Optimization options
    opts = optimoptions('fmincon', ...
        'Display', 'iter', ...
        'MaxIterations', 100, ...
        'MaxFunctionEvaluations', 500, ...
        'TolFun', 1e-3, ...
        'TolX', 1e-3, ...
        'UseParallel', false);

    % Run optimization
    [x_opt, lifetime_neg, exitflag, output] = fmincon(...
        objective, x0, [], [], [], [], lb, ub, @(x) constraint_wrapper(x, beam, ring, cavities), opts);

    max_lifetime = -lifetime_neg;

    % Extract optimal parameters
    optimized_params = struct();
    optimized_params.V_main = x_opt(1);
    optimized_params.detune_hc = x_opt(2);
    optimized_params.exitflag = exitflag;
    optimized_params.iterations = output.iterations;

    % Store history
    optimization_history = struct();
    optimization_history.x0 = x0;
    optimization_history.objective_values = output.funcCount;

    fprintf('\n===== OPTIMIZATION RESULTS =====\n');
    fprintf('Optimal main cavity voltage: %.2f MV\n', x_opt(1)/1e6);
    fprintf('Optimal HC detuning: %.1f kHz\n', x_opt(2)/1e3);
    fprintf('Maximum lifetime achieved: %.1f hours\n', max_lifetime);
    fprintf('Exit flag: %d (1=converged)\n', exitflag);
    fprintf('Iterations: %d\n', output.iterations);
    fprintf('================================\n\n');
end

function [c, ceq] = constraint_wrapper(x, beam, ring, cavities)
    % Wrapper for constraints
    c = [];
    ceq = [];

    % Unpack parameters
    opt_params = struct('V_main', x(1), 'detune_hc', x(2));

    % Get number of violated constraints
    [~, n_violated] = touschek_lifetime_objective(beam, ring, cavities, opt_params);

    % Inequality constraint: n_violated <= 0
    c = n_violated - 0.5;  % Soft constraint
    ceq = [];
end
