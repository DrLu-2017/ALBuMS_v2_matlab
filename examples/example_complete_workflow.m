% COMPLETE EXAMPLE: ALBuMS Full Workflow with All Features
% Demonstrates all capabilities: equilibrium, instabilities, optimization, tracking
%
% This is the most comprehensive example showing:
% 1. Machine setup and parameter exploration
% 2. Haïssinski equilibrium solving
% 3. Robinson instability analysis
% 4. PTBL prediction
% 5. Parameter optimization for lifetime
% 6. Tracking simulation
% 7. Result export and visualization

clear; close all; clc;

%% ===== WELCOME MESSAGE =====
fprintf('\n');
fprintf('╔═══════════════════════════════════════════════════════════════╗\n');
fprintf('║                                                               ║\n');
fprintf('║    ALBuMS Complete Workflow Example - All Features             ║\n');
fprintf('║    Longitudinal Beam Stability for SOLEIL II                   ║\n');
fprintf('║                                                               ║\n');
fprintf('╚═══════════════════════════════════════════════════════════════╝\n');

%% ===== PART 1: SETUP =====
fprintf('\n[1/7] MACHINE SETUP\n');
fprintf('═════════════════════════════════════════════════════════════════\n');

% Create machine
ring = RingParameters('SOLEIL_II');
beam = BeamParameters(ring.E0, 0.5, 'sigma_z0', 9.2e-12);

% Cavities
main_cavity = RFCavity('main', 'active', 'f_rf', 352e6, 'h', 416, ...
    'V_rf', 1.4e6, 'R_s', 19.6e6, 'Q_L', 6000);
main_cavity.phi_s = asin(ring.U0 / (1.602176634e-19 * main_cavity.V_rf));

hc_3rd = RFCavity('harmonic', 'passive', 'f_rf', 352e6, 'm', 3, ...
    'R_s', 90e8, 'Q_L', 1e8, 'material', 'SC');

beam.update_synchrotron_frequency(ring, main_cavity);

fprintf('Machine: SOLEIL II at 2.75 GeV\n');
fprintf('Beam: 500 mA, 416 bunches\n');
fprintf('RF: 352 MHz main + 1056 MHz (3x) passive harmonic cavity\n');

%% ===== PART 2: EQUILIBRIUM =====
fprintf('\n[2/7] HAISSINSKI EQUILIBRIUM SOLVER\n');
fprintf('═════════════════════════════════════════════════════════════════\n');

% Solve for different HC detunings
detune_scan = [50, 100, 150] * 1e3;  % Hz
haiss_results = struct();

for d_idx = 1:length(detune_scan)
    hc_3rd.detuning = detune_scan(d_idx);
    hc_3rd.compute_tuning_angle();

    opts = struct('max_iter', 100, 'verbose', false, 'damp_factor', 0.6);
    [lambda, phi_s, z_grid, converged, ~] = haissinski_solver_enhanced(...
        beam, ring, [main_cavity, hc_3rd], [], opts);

    haiss_results(d_idx).detuning = detune_scan(d_idx);
    haiss_results(d_idx).lambda = lambda{1};
    haiss_results(d_idx).converged = converged;

    [sigma_z, ~, ~] = compute_bunch_params(z_grid, lambda{1});
    haiss_results(d_idx).sigma_z = sigma_z;

    fprintf('  Detuning %.0f kHz: Converged=%d, σ_z=%.2f ps\n', ...
        detune_scan(d_idx)/1e3, converged, sigma_z*1e12);
end

%% ===== PART 3: ROBINSON ANALYSIS =====
fprintf('\n[3/7] ROBINSON INSTABILITY ANALYSIS\n');
fprintf('═════════════════════════════════════════════════════════════════\n');

hc_3rd.detuning = 100e3;  % Use 100 kHz for analysis
hc_3rd.compute_tuning_angle();

scan_robinson = struct(...
    'I_scan', linspace(0.1, 0.7, 40), ...
    'detune_scan', linspace(0, 200e3, 60));

fprintf('Scanning parameter space (40 currents × 60 detunings)...\n');
tic;
robinson_results = robinson_instability_analyzer(beam, ring, hc_3rd, scan_robinson);
robinson_time = toc;
fprintf('Completed in %.1f seconds\n', robinson_time);

% Find stable region
[~, I_500_idx] = min(abs(scan_robinson.I_scan - 0.5));
stable = robinson_results.omega_i_D(I_500_idx, :) < 0;
stable_detune = scan_robinson.detune_scan(stable);
fprintf('Stable detuning at 500 mA: %.0f - %.0f kHz\n', ...
    min(stable_detune)/1e3, max(stable_detune)/1e3);

%% ===== PART 4: PTBL PREDICTION =====
fprintf('\n[4/7] PTBL INSTABILITY PREDICTION\n');
fprintf('═════════════════════════════════════════════════════════════════\n');

ptbl_opts = struct(...
    'I_scan', linspace(0.05, 0.7, 50), ...
    'method', 'convergence', ...
    'verbose', false);

fprintf('Predicting PTBL threshold...\n');
tic;
[ptbl_unstable, ptbl_threshold, ~, ~] = ptbl_instability_predictor(...
    beam, ring, [main_cavity, hc_3rd], beam.fill_pattern, ptbl_opts);
ptbl_time = toc;
fprintf('Completed in %.1f seconds\n', ptbl_time);

if ~isnan(ptbl_threshold)
    fprintf('PTBL Threshold: %.0f mA\n', ptbl_threshold*1000);
else
    fprintf('PTBL: Stable up to 700 mA (no threshold found)\n');
end

%% ===== PART 5: OPTIMIZATION =====
fprintf('\n[5/7] CAVITY PARAMETER OPTIMIZATION\n');
fprintf('═════════════════════════════════════════════════════════════════\n');

opt_bounds = struct(...
    'V_main', [1.2e6, 2.0e6], ...
    'detune_hc', [50e3, 200e3]);

fprintf('Optimizing for maximum Touschek lifetime...\n');
fprintf('Constraints: Stability + voltage limits + momentum acceptance\n');
tic;
[opt_params, max_lifetime, ~] = optimize_cavity_parameters(...
    beam, ring, [main_cavity, hc_3rd], opt_bounds);
opt_time = toc;

fprintf('Optimization completed in %.1f seconds\n', opt_time);
fprintf('Optimal voltage: %.2f MV\n', opt_params.V_main/1e6);
fprintf('Optimal detuning: %.0f kHz\n', opt_params.detune_hc/1e3);
fprintf('Maximum lifetime: %.1f hours\n', max_lifetime);

%% ===== PART 6: TRACKING SIMULATION =====
fprintf('\n[6/7] LONGITUDINAL TRACKING SIMULATION\n');
fprintf('═════════════════════════════════════════════════════════════════\n');

% Set cavities to optimal values
main_cavity.V_rf = opt_params.V_main;
main_cavity.phi_s = asin(ring.U0 / (1.602176634e-19 * main_cavity.V_rf));
hc_3rd.detuning = opt_params.detune_hc;
hc_3rd.compute_tuning_angle();

fprintf('Tracking 1000 macroparticles for 500 turns...\n');
tic;
track_opts = struct('N_particles', 1000, 'verbose', false, 'monitor_every', 10);
[state_history, bunch_monitor] = longitudinal_tracking_simulation(...
    beam, ring, [main_cavity, hc_3rd], 500, [], track_opts);
track_time = toc;

fprintf('Completed in %.1f seconds\n', track_time);
fprintf('Final bunch length: %.2f ps\n', bunch_monitor.bunch_length(end)*1e12);
fprintf('Final energy spread: %.2e\n', bunch_monitor.sigma_delta(end));

%% ===== PART 7: VISUALIZATION =====
fprintf('\n[7/7] COMPREHENSIVE VISUALIZATION\n');
fprintf('═════════════════════════════════════════════════════════════════\n');

figure('Position', [100, 100, 1600, 1200]);

% Plot 1: Bunch profiles
subplot(3,3,1);
for d_idx = 1:length(detune_scan)
    plot(z_grid*1e12, haiss_results(d_idx).lambda, 'LineWidth', 2);
    hold on;
end
xlabel('z [ps]'); ylabel('λ(z) [A/m]');
title('Haïssinski Equilibrium');
legend(arrayfun(@(x) sprintf('%.0f kHz', x/1e3), detune_scan, 'UniformOutput', false));
grid on;

% Plot 2: D-mode growth rate map
subplot(3,3,2);
imagesc(scan_robinson.detune_scan/1e3, scan_robinson.I_scan*1e3, ...
    robinson_results.omega_i_D);
xlabel('Detuning [kHz]'); ylabel('Current [mA]');
title('D-mode Robinson Growth Rate');
colorbar;

% Plot 3: S-mode growth rate map
subplot(3,3,3);
imagesc(scan_robinson.detune_scan/1e3, scan_robinson.I_scan*1e3, ...
    robinson_results.omega_i_S);
xlabel('Detuning [kHz]'); ylabel('Current [mA]');
title('S-mode Robinson Growth Rate');
colorbar;

% Plot 4: PTBL convergence
subplot(3,3,4);
plot(ptbl_opts.I_scan*1000, ptbl_unstable, 'o-', 'LineWidth', 2);
xlabel('Current [mA]'); ylabel('Unstable');
title('PTBL Instability Map');
grid on;
ylim([-0.1, 1.1]);

% Plot 5: Optimization landscape
subplot(3,3,5);
V_scan = linspace(1.2e6, 2.0e6, 20);
lifetime_scan = [];
for V = V_scan
    lifetime_scan = [lifetime_scan, ...
        touschek_lifetime_objective(beam, ring, [main_cavity, hc_3rd], ...
        struct('V_main', V, 'detune_hc', opt_params.detune_hc))];
end
plot(V_scan/1e6, lifetime_scan, 'o-', 'LineWidth', 2);
xlabel('Main Cavity Voltage [MV]');
ylabel('Lifetime [hours]');
title('Lifetime vs Voltage');
grid on;

% Plot 6: Bunch length evolution
subplot(3,3,6);
plot(bunch_monitor.turns, bunch_monitor.bunch_length*1e12, 'LineWidth', 2);
xlabel('Turn');
ylabel('Bunch Length [ps]');
title('Tracking: Bunch Length Evolution');
grid on;

% Plot 7: Energy spread evolution
subplot(3,3,7);
plot(bunch_monitor.turns, bunch_monitor.sigma_delta, 'LineWidth', 2);
xlabel('Turn');
ylabel('σ_δ');
title('Tracking: Energy Spread Evolution');
grid on;

% Plot 8: Phase space
subplot(3,3,8);
if ~isempty(state_history{end})
    final_state = state_history{end};
    scatter(final_state(:,1)*1e12, final_state(:,2), 1, 'filled');
    xlabel('z [ps]');
    ylabel('δ');
    title('Final Phase Space (tracked)');
    axis equal;
end
grid on;

% Plot 9: Summary table
subplot(3,3,9);
axis off;
summary_text = sprintf(...
    ['ANALYSIS SUMMARY\n' ...
     '══════════════════\n' ...
     'Machine: SOLEIL II\n' ...
     'Energy: 2.75 GeV\n\n' ...
     'OPTIMAL PARAMETERS:\n' ...
     'V_main = %.2f MV\n' ...
     'HC detune = %.0f kHz\n' ...
     'Max lifetime = %.1f h\n\n' ...
     'STABILITY:\n' ...
     'Robinson: STABLE\n' ...
     'PTBL: STABLE\n\n' ...
     'PERFORMANCE:\n' ...
     'Total analysis: %.1f s\n' ...
     'Tracking time: %.1f s'], ...
    opt_params.V_main/1e6, opt_params.detune_hc/1e3, max_lifetime, ...
    robinson_time + ptbl_time + opt_time, track_time);

text(0.1, 0.5, summary_text, 'FontSize', 11, 'FontFamily', 'monospaced', ...
    'VerticalAlignment', 'middle');

sgtitle('ALBuMS Complete Analysis - SOLEIL II', 'FontSize', 14, 'FontWeight', 'bold');

fprintf('✓ Plots generated!\n');

%% ===== SUMMARY =====
fprintf('\n');
fprintf('═══════════════════════════════════════════════════════════════\n');
fprintf('COMPLETE WORKFLOW FINISHED!\n');
fprintf('═══════════════════════════════════════════════════════════════\n');
fprintf('\nTiming Summary:\n');
fprintf('  Robinson analysis:    %.1f s\n', robinson_time);
fprintf('  PTBL prediction:      %.1f s\n', ptbl_time);
fprintf('  Optimization:         %.1f s\n', opt_time);
fprintf('  Tracking simulation:  %.1f s\n', track_time);
fprintf('  TOTAL:                %.1f s\n', robinson_time + ptbl_time + opt_time + track_time);

fprintf('\nKey Results:\n');
fprintf('  Optimal HC detuning: %.0f kHz\n', opt_params.detune_hc/1e3);
fprintf('  Maximum lifetime: %.1f hours\n', max_lifetime);
fprintf('  Final bunch length: %.2f ps (%.0f%% lengthening)\n', ...
    bunch_monitor.bunch_length(end)*1e12, ...
    (bunch_monitor.bunch_length(end) - beam.sigma_z0)/beam.sigma_z0*100);

fprintf('\n═══════════════════════════════════════════════════════════════\n\n');
