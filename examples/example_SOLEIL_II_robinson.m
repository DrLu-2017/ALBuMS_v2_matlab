% Example: Robinson Instability Analysis for SOLEIL II
% Based on Gamelin et al., 2nd HarmonLIP Workshop (2024)

clear; close all; clc;

%% Add path to source files
addpath('src/core');
addpath('src/instabilities');
addpath('src/utilities');

%% Define SOLEIL II parameters

% Ring parameters
ring = struct();
ring.E0 = 2.75e9;  % Beam energy [eV]
ring.circumference = 354.1;  % Ring circumference [m]
ring.alpha_c = 9.4e-5;  % Momentum compaction factor
ring.U0 = 682e3 * 1.602176634e-19;  % Energy loss per turn [J]
ring.tau_s = 11.9e-3;  % Synchrotron radiation damping time [s]
ring.T0 = ring.circumference / 299792458;  % Revolution period [s]

% Beam parameters
beam = BeamParameters(ring.E0, 0.5, ...  % 500 mA
    'sigma_z0', 9.2e-12, ...  % 9.2 ps natural bunch length
    'sigma_delta0', 1e-3, ...
    'N_bunches', 416);

% Main cavity (352 MHz, 4 ESRF-EBS type)
main_cavity = RFCavity('main', 'active', ...
    'f_rf', 352e6, ...
    'h', 416, ...
    'm', 1, ...
    'V_rf', 1.4e6, ...
    'R_s', 19.6e6, ...
    'Q_0', 34000, ...
    'Q_L', 6000);

% Compute synchronous phase for main cavity
e = 1.602176634e-19;
main_cavity.phi_s = asin(ring.U0 / (e * main_cavity.V_rf));

% Update beam synchrotron frequency
beam.update_synchrotron_frequency(ring, main_cavity);

fprintf('SOLEIL II Parameters:\n');
fprintf('  Beam energy: %.3f GeV\n', ring.E0/1e9);
fprintf('  Beam current: %.0f mA\n', beam.I0*1e3);
fprintf('  Synchrotron frequency: %.3f kHz\n', beam.f_s0/1e3);
fprintf('  Main cavity voltage: %.2f MV\n', main_cavity.V_rf/1e6);
fprintf('  Synchronous phase: %.2f deg\n', main_cavity.phi_s*180/pi);

%% Passive 3rd Harmonic Cavity (Superconducting)

hc_3rd = RFCavity('harmonic', 'passive', ...
    'f_rf', 352e6, ...
    'm', 3, ...
    'R_s', 90e8, ...  % Very high for SC
    'Q_0', 1e8, ...
    'Q_L', 1e8, ...
    'material', 'SC');

%% Scan parameters for Robinson instability

scan_params = struct();
scan_params.I_scan = linspace(0.1, 0.6, 50);  % 100-600 mA
scan_params.detune_scan = linspace(0, 200e3, 100);  % 0-200 kHz detuning

%% Run Robinson instability analysis

fprintf('\nRunning Robinson instability analysis...\n');
tic;
results = robinson_instability_analyzer(beam, ring, hc_3rd, scan_params);
elapsed = toc;
fprintf('Analysis completed in %.1f seconds\n', elapsed);

%% Plot results

figure('Position', [100, 100, 1200, 800]);

% S-mode growth rate
subplot(2,3,1);
imagesc(scan_params.detune_scan/1e3, scan_params.I_scan*1e3, results.omega_i_S);
xlabel('Detuning [kHz]');
ylabel('Current [mA]');
title('S-mode Growth Rate');
colorbar;
colormap(gca, 'jet');

% D-mode growth rate
subplot(2,3,2);
imagesc(scan_params.detune_scan/1e3, scan_params.I_scan*1e3, results.omega_i_D);
xlabel('Detuning [kHz]');
ylabel('Current [mA]');
title('D-mode Growth Rate (CRITICAL)');
colorbar;
colormap(gca, 'jet');
caxis([-1000, 1000]);

% Stability map
subplot(2,3,3);
imagesc(scan_params.detune_scan/1e3, scan_params.I_scan*1e3, results.stability_map);
xlabel('Detuning [kHz]');
ylabel('Current [mA]');
title('Stability Map');
colorbar;
colormap(gca, [0 1 0; 1 0 0; 0 0 1; 1 1 0]);  % Green=stable, Red=S-unstable, Blue=D-unstable, Yellow=both
caxis([0, 3]);

% S-mode frequency
subplot(2,3,4);
imagesc(scan_params.detune_scan/1e3, scan_params.I_scan*1e3, results.omega_r_S/(2*pi*1e3));
xlabel('Detuning [kHz]');
ylabel('Current [mA]');
title('S-mode Frequency [kHz]');
colorbar;

% D-mode frequency
subplot(2,3,5);
imagesc(scan_params.detune_scan/1e3, scan_params.I_scan*1e3, results.omega_r_D/(2*pi*1e3));
xlabel('Detuning [kHz]');
ylabel('Current [mA]');
title('D-mode Frequency [kHz]');
colorbar;

% Cut at 500 mA
subplot(2,3,6);
[~, I_idx] = min(abs(scan_params.I_scan - 0.5));
plot(scan_params.detune_scan/1e3, results.omega_i_S(I_idx,:), 'b-', 'LineWidth', 2); hold on;
plot(scan_params.detune_scan/1e3, results.omega_i_D(I_idx,:), 'r-', 'LineWidth', 2);
yline(0, 'k--');
xlabel('Detuning [kHz]');
ylabel('Growth Rate [1/s]');
title('Growth Rates at 500 mA');
legend('S-mode', 'D-mode', 'Stability boundary');
grid on;

sgtitle('Robinson Instability Analysis - SOLEIL II 3rd HC');

%% Find stable operating region at 500 mA

I_target = 0.5;  % 500 mA
[~, I_idx] = min(abs(scan_params.I_scan - I_target));

stable_S = results.omega_i_S(I_idx,:) < 0;
stable_D = results.omega_i_D(I_idx,:) < 0;
stable_both = stable_S & stable_D;

stable_detunings = scan_params.detune_scan(stable_both);

if ~isempty(stable_detunings)
    fprintf('\nStable detuning range at %.0f mA:\n', I_target*1e3);
    fprintf('  %.1f kHz to %.1f kHz\n', min(stable_detunings)/1e3, max(stable_detunings)/1e3);
else
    fprintf('\nNo stable detuning found at %.0f mA!\n', I_target*1e3);
    fprintf('D-mode Robinson instability prevents operation.\n');
end

fprintf('\nNote: D-mode instability is ANTI-DAMPED by synchrotron radiation!\n');
fprintf('This is characteristic of passive superconducting harmonic cavities.\n');
