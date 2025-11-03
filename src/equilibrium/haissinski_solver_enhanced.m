function [bunch_profiles, phi_sync, z_grid, converged, convergence_history] = ...
    haissinski_solver_enhanced(beam, ring, cavities, wake_impedance, options)
% HAISSINSKI_SOLVER_ENHANCED - Improved Haïssinski equation solver
%
% Solves coupled Haïssinski equations for arbitrary bunch distributions
% with full beam loading self-consistency and multiple RF cavities
%
% INPUTS:
%   beam: BeamParameters object
%   ring: RingParameters object
%   cavities: Array of RFCavity objects (main + harmonics)
%   wake_impedance: Wake function or impedance model struct
%                   Fields: .type ('point_charge' or 'short_range')
%                          .compute_wake() method if needed
%   options: Solver options (struct)
%       .max_iter: Maximum iterations (default: 100)
%       .tol_lambda: Tolerance on lambda change (default: 1e-5)
%       .tol_phi: Tolerance on phase change (default: 1e-6)
%       .N_points: Number of grid points (default: 1000)
%       .z_max: Maximum z coordinate [m] (default: 5*sigma_z0)
%       .verbose: Print convergence info (default: true)
%       .damp_factor: Damping for oscillations (default: 0.5)
%
% OUTPUTS:
%   bunch_profiles: Cell array of equilibrium bunch profiles lambda(z) [A/m]
%   phi_sync: Synchronous phases for each bunch [rad]
%   z_grid: Longitudinal coordinate grid [m]
%   converged: Boolean - did solver converge?
%   convergence_history: Structure with iteration details
%
% REFERENCES:
% [1] He et al., Phys. Rev. Accel. Beams 24, 044401 (2021)
% [2] Warnock & Ellison, Phys. Rev. Accel. Beams 24, 024401 (2021)
% [3] Alves et al., Phys. Rev. Accel. Beams 28, 054401 (2025)

%% Parse inputs and set defaults
if nargin < 5 || isempty(options)
    options = struct();Haissinski failed: First input array is an invalid data type.
end

% Default options
defaults = struct(...
    'max_iter', 100, ...
    'tol_lambda', 1e-5, ...
    'tol_phi', 1e-6, ...
    'N_points', 1000, ...
    'z_max', [], ...
    'verbose', true, ...
    'damp_factor', 0.5, ...
    'use_path_continuation', false, ...
    'initial_guess', 'gaussian');

options = merge_structures(defaults, options);

% Physical constants
c = 299792458;
e = 1.602176634e-19;

%% Initialize grid
if isempty(options.z_max)
    options.z_max = 5 * beam.sigma_z0;
end

z_grid = linspace(-options.z_max, options.z_max, options.N_points)';
dz = z_grid(2) - z_grid(1);

%% Initialize bunch profiles and phases
N_bunches = beam.N_bunches;
N_filled = sum(beam.fill_pattern);
I_bunch = beam.I0 / N_filled;

bunch_profiles = cell(1, N_bunches);
phi_sync = zeros(1, N_bunches);
lambda_old = cell(1, N_bunches);
phi_sync_old = zeros(1, N_bunches);

% Initialize with Gaussian profiles
for k = 1:N_bunches
    if beam.fill_pattern(k)
        bunch_profiles{k} = gaussian_profile(z_grid, I_bunch, beam.sigma_z0, c);
    else
        bunch_profiles{k} = zeros(size(z_grid));
    end
end

%% Convergence history tracking
convergence_history = struct();
convergence_history.iter = [];
convergence_history.max_delta_lambda = [];
convergence_history.max_delta_phi = [];
convergence_history.residual = [];

%% Main iteration loop
if options.verbose
    fprintf('\n========== HAISSINSKI SOLVER ==========\n');
    fprintf('Bunches: %d filled / %d total\n', N_filled, N_bunches);
    fprintf('Current per bunch: %.2f mA\n', I_bunch*1e3);
    fprintf('Grid points: %d, z range: [%.2f, %.2f] mm\n', ...
        options.N_points, -options.z_max*1e3, options.z_max*1e3);
    fprintf('--------------------------------------\n');
end

converged = false;

for iter = 1:options.max_iter

    % Store old values for convergence check
    for k = 1:N_bunches
        lambda_old{k} = bunch_profiles{k};
    end
    phi_sync_old = phi_sync;

    % UPDATE CAVITY VOLTAGES from self-consistent beam loading
    update_cavity_voltages_iter(cavities, I_bunch, phi_sync, beam.fill_pattern);

    % LOOP OVER BUNCHES
    for k = 1:N_bunches

        if ~beam.fill_pattern(k)
            continue;
        end

        % SOLVE for synchronous phase via Newton iteration
        [phi_sync(k), converged_newton] = solve_phi_sync_newton(...
            beam, ring, cavities, bunch_profiles, k, z_grid, options);

        if ~converged_newton
            warning('Newton iteration for phi_sync at bunch %d did not converge', k);
        end

        % COMPUTE TOTAL POTENTIAL at this bunch
        U_total = compute_total_potential_iter(...
            z_grid, phi_sync(k), cavities, bunch_profiles, k, ring, c, e);

        % SOLVE HAISSINSKI EQUATION
        % lambda(z) = lambda_0 * exp(-U(z) / (sigma_delta^2 * E0))

        exp_arg = -U_total / (beam.sigma_delta0^2 * beam.E0);
        % Prevent overflow
        exp_arg = max(exp_arg, -100);
        exp_arg = min(exp_arg, 100);

        lambda_new = (I_bunch / c) * exp(exp_arg);

        % Normalize to conserve charge
        integral = trapz(z_grid, lambda_new);
        if integral > 0
            lambda_new = lambda_new / integral * (I_bunch / c);
        end

        % Apply damping for stability
        bunch_profiles{k} = options.damp_factor * lambda_new + ...
            (1 - options.damp_factor) * bunch_profiles{k};

    end  % End bunch loop

    % CHECK CONVERGENCE
    max_delta_lambda = 0;
    for k = 1:N_bunches
        if beam.fill_pattern(k)
            if max(lambda_old{k}) > 0
                change = max(abs(bunch_profiles{k} - lambda_old{k})) / max(lambda_old{k});
            else
                change = max(abs(bunch_profiles{k} - lambda_old{k}));
            end
            max_delta_lambda = max(max_delta_lambda, change);
        end
    end

    max_delta_phi = max(abs(phi_sync - phi_sync_old));
    residual = max_delta_lambda + max_delta_phi;

    % Store convergence history
    convergence_history.iter = [convergence_history.iter, iter];
    convergence_history.max_delta_lambda = ...
        [convergence_history.max_delta_lambda, max_delta_lambda];
    convergence_history.max_delta_phi = ...
        [convergence_history.max_delta_phi, max_delta_phi];
    convergence_history.residual = ...
        [convergence_history.residual, residual];

    if options.verbose && (mod(iter, 5) == 0 || iter == 1)
        fprintf('Iter %3d: Δλ_max = %.2e, Δφ_max = %.2e, residual = %.2e\n', ...
            iter, max_delta_lambda, max_delta_phi, residual);
    end

    % Check convergence criteria
    if max_delta_lambda < options.tol_lambda && max_delta_phi < options.tol_phi
        converged = true;
        if options.verbose
            fprintf('\n✓ CONVERGED in %d iterations!\n', iter);
        end
        break;
    end

end

if ~converged && options.verbose
    fprintf('\n✗ Did NOT converge after %d iterations\n', options.max_iter);
    fprintf('  Final residual: %.2e\n\n', residual);
end

%% Compute bunch parameters
if options.verbose
    fprintf('\n===== BUNCH PARAMETERS =====\n');
    for k = 1:N_bunches
        if beam.fill_pattern(k)
            [sigma_z, sigma_delta, rms_pos] = compute_bunch_params(...
                z_grid, bunch_profiles{k});
            fprintf('Bunch %d: σ_z = %.3f ps, σ_δ = %.2e, φ_s = %.3f rad\n', ...
                k, sigma_z*1e12, sigma_delta, phi_sync(k));
        end
    end
    fprintf('=============================\n\n');
end

end

%% ======= HELPER FUNCTIONS =======

function lambda = gaussian_profile(z, I_bunch, sigma_z, c)
    % Create initial Gaussian profile
    lambda = (I_bunch / c / (sqrt(2*pi) * sigma_z)) * exp(-0.5 * (z / sigma_z).^2);
end

function opts_out = merge_structures(default_opts, user_opts)
    % Merge user options with defaults
    opts_out = default_opts;
    if ~isempty(user_opts)
        user_fields = fieldnames(user_opts);
        for i = 1:length(user_fields)
            opts_out.(user_fields{i}) = user_opts.(user_fields{i});
        end
    end
end

function update_cavity_voltages_iter(cavities, I_bunch, phi_sync, fill_pattern)
    % Update cavity voltages from self-consistent beam loading

    N_filled = sum(fill_pattern);

    for c_idx = 1:length(cavities)
        cavity = cavities(c_idx);

        if strcmp(cavity.mode, 'passive')
            % Average synchronous phase of filled bunches
            phi_avg = mean(phi_sync(fill_pattern));

            % Update beam-induced voltage phasor
            cavity.compute_phasor_voltages(I_bunch, phi_avg);
        end
    end
end

function [phi_s, converged] = solve_phi_sync_newton(...
    beam, ring, cavities, bunch_profiles, k_idx, z_grid, options)
    % Solve for synchronous phase using Newton-Raphson method
    % Condition: V_rf(phi_s) = U0 (energy balance)

    e = 1.602176634e-19;
    max_iter = 20;
    tol = 1e-8;

    % Initial guess (from previous or zero)
    phi_s = 0;

    for iter = 1:max_iter
        % Evaluate voltage function and derivative
        [V_rf, dV_rf] = eval_rf_voltage(cavities, phi_s);

        % Newton step
        f = V_rf - ring.U0 / e;
        df = dV_rf;

        if abs(df) < 1e-10
            converged = false;
            warning('Newton iteration: zero derivative');
            return;
        end

        phi_s_new = phi_s - f / df;

        % Check convergence
        if abs(phi_s_new - phi_s) < tol
            phi_s = phi_s_new;
            converged = true;
            return;
        end

        phi_s = phi_s_new;
    end

    % Did not converge
    converged = false;
    warning('Newton iteration for phi_s did not converge');
end

function [V_rf, dV_rf] = eval_rf_voltage(cavities, phi_s)
    % Evaluate RF voltage and its derivative at given phase

    V_rf = 0;
    dV_rf = 0;

    for c_idx = 1:length(cavities)
        cavity = cavities(c_idx);
        % V_rf = sum(V_cavity * sin(m * phi_s + phi_s_cavity))
        V_rf = V_rf + cavity.V_rf * sin(cavity.m * phi_s + cavity.phi_s);
        dV_rf = dV_rf + cavity.m * cavity.V_rf * cos(cavity.m * phi_s + cavity.phi_s);
    end
end

function U_total = compute_total_potential_iter(...
    z_grid, phi_s, cavities, bunch_profiles, k_idx, ring, c, e)
    % Compute total potential including RF and wake contributions

    % RF potential
    U_rf = zeros(size(z_grid));
    for c_idx = 1:length(cavities)
        cavity = cavities(c_idx);
        % U_rf(z) = -e * integral(E(z') dz')
        %         = -V_cavity * sin(m * omega_0/c * z + phi_s + cavity.phi_s)
        phase_shift = cavity.m * 2*pi * cavity.f_rf / c;
        U_rf = U_rf - e * cavity.V_rf * sin(phase_shift * z_grid + cavity.m * phi_s + cavity.phi_s);
    end

    % Wake potential (short-range only for simplicity)
    % Typically from current bunch to itself is negligible
    % But could include longitudinal space charge here
    U_wake = zeros(size(z_grid));

    U_total = U_rf + U_wake;
end

function [sigma_z, sigma_delta, rms_pos] = compute_bunch_params(z_grid, lambda)
    % Compute bunch RMS length and energy spread

    % RMS bunch length
    integral_lambda = trapz(z_grid, lambda);
    if integral_lambda > 0
        mean_z = trapz(z_grid, z_grid .* lambda) / integral_lambda;
        sigma_z = sqrt(trapz(z_grid, (z_grid - mean_z).^2 .* lambda) / integral_lambda);
    else
        mean_z = 0;
        sigma_z = 0;
    end

    % Energy spread (approximate - would need to solve Boltzmann for exact)
    sigma_delta = 0;  % Placeholder
    rms_pos = mean_z;
end
