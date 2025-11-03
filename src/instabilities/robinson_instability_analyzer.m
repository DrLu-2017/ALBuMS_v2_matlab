function [results] = robinson_instability_analyzer(beam, ring, cavity, scan_params)
% ROBINSON_INSTABILITY_ANALYZER - Analyze Robinson instabilities
%
% Computes S-mode and D-mode Robinson instabilities for passive harmonic cavities
% Implements modified Robinson equation with damping effects
%
% Inputs:
%   beam: BeamParameters object
%   ring: RingParameters object  
%   cavity: RFCavity object (harmonic cavity)
%   scan_params: Structure with scan parameters
%       - I_scan: Current values to scan [A]
%       - detune_scan: Detuning values to scan [Hz]
%
% Outputs:
%   results: Structure containing:
%       - omega_r_S, omega_i_S: S-mode frequency and growth rate
%       - omega_r_D, omega_i_D: D-mode frequency and growth rate
%       - stability_map: 2D map of stability regions
%
% References:
% [1] He et al., Phys. Rev. Accel. Beams 26, 064403 (2023)
% [2] He et al., Phys. Rev. Accel. Beams 27, 064402 (2024)

%% Physical constants
c = 299792458;  % Speed of light [m/s]
e = 1.602176634e-19;  % Elementary charge [C]

%% Initialize results
N_I = length(scan_params.I_scan);
N_detune = length(scan_params.detune_scan);

results.I_scan = scan_params.I_scan;
results.detune_scan = scan_params.detune_scan;

results.omega_r_S = zeros(N_I, N_detune);
results.omega_i_S = zeros(N_I, N_detune);
results.omega_r_D = zeros(N_I, N_detune);
results.omega_i_D = zeros(N_I, N_detune);

%% Scan parameter space
fprintf('Scanning Robinson stability...\n');
for i_idx = 1:N_I
    for d_idx = 1:N_detune
        % Update beam current and cavity detuning
        I_current = scan_params.I_scan(i_idx);
        detune_current = scan_params.detune_scan(d_idx);

        cavity.detuning = detune_current;
        cavity.compute_tuning_angle();

        % Find S-mode and D-mode eigenmodes
        [omega_S, omega_D] = find_robinson_modes(I_current, beam, ring, cavity);

        results.omega_r_S(i_idx, d_idx) = real(omega_S);
        results.omega_i_S(i_idx, d_idx) = imag(omega_S);
        results.omega_r_D(i_idx, d_idx) = real(omega_D);
        results.omega_i_D(i_idx, d_idx) = imag(omega_D);
    end

    if mod(i_idx, 10) == 0
        fprintf('  Progress: %d/%d currents completed\n', i_idx, N_I);
    end
end

%% Create stability map
results.stability_map = create_stability_map(results);

fprintf('Robinson instability analysis complete.\n');
end

%% Helper function: Find eigenm modes
function [omega_S, omega_D] = find_robinson_modes(I0, beam, ring, cavity)
% Find S-mode (near synchrotron frequency) and D-mode (near detuning)

c = 299792458;
e = 1.602176634e-19;

% Revolution frequency
omega_0 = 2*pi*c / ring.circumference;

% Synchrotron frequency (from main cavity)
omega_s = beam.omega_s0;

% Cavity parameters
m = cavity.m;  % Harmonic number
omega_c = 2*pi * cavity.f_res;  % Cavity resonance
Q = cavity.Q_L;
R = cavity.R_s;

% Damping rate
gamma = 1 / ring.tau_s;

% Define search grids
% S-mode: search near omega_s
omega_r_S_range = linspace(0.5*omega_s, 1.5*omega_s, 200);
omega_i_S_range = linspace(-2*gamma, 2*gamma, 200);

% D-mode: search near detuning frequency
omega_detune = 2*pi * abs(cavity.detuning);
omega_r_D_range = linspace(0.5*omega_detune, 1.5*omega_detune, 200);
omega_i_D_range = linspace(-2*gamma, 10*gamma, 200);  % D-mode can be antidamped

% Find S-mode
g_S = zeros(length(omega_r_S_range), length(omega_i_S_range));
for i = 1:length(omega_r_S_range)
    for j = 1:length(omega_i_S_range)
        Omega = omega_r_S_range(i) + 1i*omega_i_S_range(j);
        g_S(i,j) = abs(robinson_equation(Omega, omega_s, omega_0, omega_c, ...
            I0, beam.E0, ring.alpha_c, Q, R, m, gamma));
    end
end
[~, idx_S] = min(g_S(:));
[i_S, j_S] = ind2sub(size(g_S), idx_S);
omega_S = omega_r_S_range(i_S) + 1i*omega_i_S_range(j_S);

% Find D-mode
g_D = zeros(length(omega_r_D_range), length(omega_i_D_range));
for i = 1:length(omega_r_D_range)
    for j = 1:length(omega_i_D_range)
        Omega = omega_r_D_range(i) + 1i*omega_i_D_range(j);
        g_D(i,j) = abs(robinson_equation(Omega, omega_s, omega_0, omega_c, ...
            I0, beam.E0, ring.alpha_c, Q, R, m, gamma));
    end
end
[~, idx_D] = min(g_D(:));
[i_D, j_D] = ind2sub(size(g_D), idx_D);
omega_D = omega_r_D_range(i_D) + 1i*omega_i_D_range(j_D);

end

%% Robinson equation
function g = robinson_equation(Omega, omega_s, omega_0, omega_c, I0, E0, alpha_c, Q, R, m, gamma)
% Modified Robinson equation with damping
% Equation: g(Omega) = Omega^2 - omega_s^2 - Z_term - damping_term
%
% Reference: He et al., Phys. Rev. Accel. Beams 26, 064403 (2023), Eq. (6)

e = 1.602176634e-19;

% Impedance term (simplified for fundamental mode of HC)
% Z||(omega) = R / (1 + iQ*(omega/omega_c - omega_c/omega))

Z_term = -1i * omega_0 * I0 * alpha_c / (2*pi * E0 / e) * ...
    (impedance_hc(m*omega_0, omega_c, R, Q) - ...
     impedance_hc(m*omega_0 + Omega, omega_c, R, Q));

% Damping term
damping_term = 2i * Omega * gamma;

g = (Omega + 1i*gamma)^2 - omega_s^2 + Z_term;

end

%% Harmonic cavity impedance
function Z = impedance_hc(omega, omega_c, R, Q)
% Longitudinal impedance of harmonic cavity fundamental mode
% Z = R / (1 + iQ*(omega/omega_c - omega_c/omega))

Z = R ./ (1 + 1i*Q*(omega/omega_c - omega_c/omega));
end

%% Create stability map
function stability_map = create_stability_map(results)
% Create 2D stability map
% Stable: omega_i < 0 for both S and D modes
% Unstable: omega_i > 0 for either mode

stability_map = zeros(size(results.omega_i_S));

% Check S-mode stability
unstable_S = results.omega_i_S > 0;

% Check D-mode stability (this is the critical one for PSHC)
unstable_D = results.omega_i_D > 0;

% Combined stability: 0=stable, 1=S-mode unstable, 2=D-mode unstable, 3=both unstable
stability_map(unstable_S & ~unstable_D) = 1;
stability_map(~unstable_S & unstable_D) = 2;
stability_map(unstable_S & unstable_D) = 3;

end
