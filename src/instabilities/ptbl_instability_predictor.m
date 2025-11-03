function [is_unstable, threshold_I, convergence_map, method_agreement] = ...
    ptbl_instability_predictor(beam, ring, cavities, fill_pattern, options)
% PTBL_INSTABILITY_PREDICTOR - Predict Periodic Transient Beam Loading instability
%
% PTBL (or Mode-1) instability occurs when the equilibrium solution becomes
% unstable to phase perturbations. It's characterized by:
%   - Very low coherent frequency (near zero)
%   - Resistance to Landau damping
%   - "Sawtooth" pattern in longitudinal phase space
%
% This function implements TWO independent prediction methods:
%   METHOD 1: Non-convergence of Haïssinski solver
%   METHOD 2: Stability analysis of mode-1 perturbation
%
% INPUTS:
%   beam: BeamParameters object
%   ring: RingParameters object
%   cavities: Array of RFCavity objects
%   fill_pattern: Logical array of filled/empty buckets
%   options: Solver options (struct)
%       .I_scan: Beam current range [A] (default: 0.1:0.05:0.6)
%       .method: 'convergence', 'perturbation', or 'both' (default: 'both')
%       .max_iter: Max iterations for Haïssinski (default: 200)
%       .damp_min: Minimum damping factor (default: 0.1)
%       .perturbation_turns: Turns to simulate (default: 1000)
%       .verbose: Print progress (default: true)
%
% OUTPUTS:
%   is_unstable: Boolean array for each current
%   threshold_I: Current at instability threshold
%   convergence_map: Structure with convergence details
%   method_agreement: How well do the two methods agree?
%
% REFERENCES:
% [1] Venturini, M. (2018). Passive higher-harmonic rf cavities with general settings
%      and multibunch instabilities in electron storage rings.
%      Phys. Rev. Accel. Beams 21, 114404
% [2] Gamelin, A., & Yamamoto, N. (2021). Equilibrium bunch density distribution
%      with multiple active and passive RF cavities. IPAC'21, MOPAB069

%% Parse options
if nargin < 5 || isempty(options)
    options = struct();
end

defaults = struct(...
    'I_scan', linspace(0.1, 0.6, 50), ...
    'method', 'both', ...
    'max_iter', 200, ...
    'damp_min', 0.1, ...
    'perturbation_turns', 1000, ...
    'verbose', true, ...
    'harmonic_cavity_idx', 2);

options = merge_structures(defaults, options);

if options.verbose
    fprintf('\n===== PTBL INSTABILITY PREDICTOR =====\n');
end

%% Method 1: Convergence Method
% Principle: PTBL instability manifests as non-convergence of the Haïssinski
% solver when trying to increase current. The equilibrium becomes bi-valued.

I_scan = options.I_scan;
N_I = length(I_scan);

convergence_map.I_scan = I_scan;
convergence_map.converged = zeros(1, N_I);
convergence_map.n_iter = zeros(1, N_I);
convergence_map.final_residual = zeros(1, N_I);
convergence_map.damp_factor_needed = zeros(1, N_I);

if strcmp(options.method, 'convergence') || strcmp(options.method, 'both')

    if options.verbose
        fprintf('\nMethod 1: Convergence Analysis\n');
        fprintf('--------------------------------\n');
    end

    for i_idx = 1:N_I
        I_current = I_scan(i_idx);
        beam_temp = beam;
        beam_temp.I0 = I_current;

        % Try increasingly loose tolerances
        converged_at_any_tol = false;
        damp_factors = [0.9, 0.7, 0.5, 0.3, options.damp_min];

        for d_idx = 1:length(damp_factors)
            opts = struct('max_iter', options.max_iter, ...
                         'damp_factor', damp_factors(d_idx), ...
                         'verbose', false);

            [~, ~, ~, conv, hist] = haissinski_solver_enhanced(...
                beam_temp, ring, cavities, [], opts);

            convergence_map.converged(i_idx) = conv;
            convergence_map.n_iter(i_idx) = length(hist.iter);
            if ~isempty(hist.residual)
                convergence_map.final_residual(i_idx) = hist.residual(end);
            end
            convergence_map.damp_factor_needed(i_idx) = damp_factors(d_idx);

            if conv
                converged_at_any_tol = true;
                break;
            end
        end

        if options.verbose && mod(i_idx, 10) == 0
            fprintf('  I = %.2f A: converged = %d, n_iter = %d, damp = %.2f\n', ...
                I_current, convergence_map.converged(i_idx), ...
                convergence_map.n_iter(i_idx), damp_factors(d_idx));
        end
    end
end

%% Method 2: Perturbation Method  
% Principle: Apply small phase perturbation with mode-1 structure
% and track whether it grows or decays

perturbation_map.I_scan = I_scan;
perturbation_map.growth_rate = zeros(1, N_I);
perturbation_map.final_amplitude = zeros(1, N_I);
perturbation_map.unstable = zeros(1, N_I);

if strcmp(options.method, 'perturbation') || strcmp(options.method, 'both')

    if options.verbose
        fprintf('\nMethod 2: Perturbation Stability\n');
        fprintf('----------------------------------\n');
    end

    for i_idx = 1:N_I
        I_current = I_scan(i_idx);
        beam_temp = beam;
        beam_temp.I0 = I_current;

        % Get equilibrium
        opts = struct('max_iter', 100, 'damp_factor', 0.5, 'verbose', false);
        [lambda_eq, phi_eq, ~, conv, ~] = haissinski_solver_enhanced(...
            beam_temp, ring, cavities, [], opts);

        if ~conv
            % If equilibrium doesn't converge, mark as potentially unstable
            perturbation_map.growth_rate(i_idx) = NaN;
            perturbation_map.unstable(i_idx) = true;
            if options.verbose
                fprintf('  I = %.2f A: Equilibrium did not converge\n', I_current);
            end
            continue;
        end

        % Apply mode-1 perturbation to phases
        % delta_phi(k, n=0) = amplitude * sin(2*pi*k/N_bunches)
        N_bunches = beam_temp.N_bunches;
        perturbation_amplitude = 1e-3;  % Small initial perturbation [rad]

        phi_perturb = phi_eq + perturbation_amplitude * sin(2*pi*(0:N_bunches-1)/N_bunches);

        % Simulate tracking with perturbation
        amplitude_history = zeros(1, options.perturbation_turns);
        amplitude_history(1) = perturbation_amplitude;

        phi_track = phi_perturb;

        for turn = 2:options.perturbation_turns
            % Simulate one turn of tracking
            % Simplified: just apply RF and collect phase error

            % RF acceleration
            phi_new = apply_rf_kick(phi_track, cavities, ring, beam_temp, perturbation_amplitude);

            % Compute mode-1 component (coherent dipole)
            phase_vec = 2*pi*(0:N_bunches-1)/N_bunches;
            mode1_real = mean(phi_new .* cos(phase_vec));
            mode1_imag = mean(phi_new .* sin(phase_vec));
            amplitude_history(turn) = sqrt(mode1_real^2 + mode1_imag_imag^2);

            phi_track = phi_new;
        end

        % Compute growth rate from amplitude history
        % growth_rate = ln(A(n) / A(n-1))
        valid_idx = amplitude_history > 1e-10;
        if sum(valid_idx) > 100
            log_amplitude = log(amplitude_history(valid_idx));
            n_points = sum(valid_idx);
            growth_rate = (log_amplitude(end) - log_amplitude(1)) / (n_points - 1);
        else
            growth_rate = 0;
        end

        perturbation_map.growth_rate(i_idx) = growth_rate;
        perturbation_map.final_amplitude(i_idx) = amplitude_history(end);
        perturbation_map.unstable(i_idx) = (growth_rate > 1e-4);  % Threshold

        if options.verbose && mod(i_idx, 10) == 0
            fprintf('  I = %.2f A: growth_rate = %.2e, A_final = %.2e\n', ...
                I_current, growth_rate, amplitude_history(end));
        end
    end
end

%% Combine methods and determine instability threshold
if strcmp(options.method, 'both')
    % Use both methods - instability if EITHER method predicts it
    is_unstable = ~convergence_map.converged | perturbation_map.unstable;
    method_agreement = sum(~convergence_map.converged == perturbation_map.unstable) / N_I;
else
    if strcmp(options.method, 'convergence')
        is_unstable = ~convergence_map.converged;
    else
        is_unstable = perturbation_map.unstable;
    end
    method_agreement = NaN;
end

%% Find instability threshold
unstable_idx = find(is_unstable);
if ~isempty(unstable_idx)
    threshold_I = I_scan(unstable_idx(1));
else
    threshold_I = NaN;
end

%% Display results
if options.verbose
    fprintf('\n========== RESULTS ===========\n');
    if ~isnan(threshold_I)
        fprintf('PTBL Instability Threshold: %.3f A (%.0f mA)\n', ...
            threshold_I, threshold_I*1e3);
    else
        fprintf('PTBL Threshold: NOT FOUND (stable up to %.0f mA)\n', ...
            max(I_scan)*1e3);
    end

    if strcmp(options.method, 'both')
        fprintf('Method Agreement: %.1f %%\n', method_agreement*100);
    end

    fprintf('==============================\n\n');
end

end

%% ======= HELPER FUNCTIONS =======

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

function phi_new = apply_rf_kick(phi_old, cavities, ring, beam, pert_ampl)
    % Apply RF kick and compute new phase
    % Simplified tracking (one turn)

    N_bunches = length(phi_old);
    phi_new = zeros(size(phi_old));

    for k = 1:N_bunches
        % Voltage function at this bunch's phase
        V_total = 0;
        for c_idx = 1:length(cavities)
            cavity = cavities(c_idx);
            V_total = V_total + cavity.V_rf * sin(cavity.m * phi_old(k) + cavity.phi_s);
        end

        % Phase change due to RF
        e = 1.602176634e-19;
        delta_phi = 2*pi * (V_total - ring.U0/e) / ring.circumference;

        phi_new(k) = phi_old(k) + delta_phi;
    end
end
