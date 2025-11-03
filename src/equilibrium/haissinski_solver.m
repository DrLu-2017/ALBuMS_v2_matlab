function [lambda, phi_s, converged] = haissinski_solver(beam, ring, cavities, wake, options)
% HAISSINSKI_SOLVER - Solve coupled Haïssinski equations for bunch profiles
%
% Computes equilibrium longitudinal bunch density distribution accounting for:
%   - Multiple RF cavities (main + harmonic)
%   - Beam loading effects
%   - Wake fields
%   - Arbitrary fill patterns
%
% Inputs:
%   beam: BeamParameters object
%   ring: RingParameters object
%   cavities: Array of RFCavity objects
%   wake: Wake function or impedance model
%   options: Structure with solver options
%
% Outputs:
%   lambda: Cell array of bunch profiles (charge density) [C/m]
%   phi_s: Synchronous phase for each bunch [rad]
%   converged: Boolean indicating convergence
%
% References:
% [1] He et al., Phys. Rev. Accel. Beams 24, 044401 (2021)
% [2] Warnock & Ellison, Phys. Rev. Accel. Beams 23, 064403 (2020)
% [3] Gamelin et al., Phys. Rev. Accel. Beams 28, 054401 (2025)

% Default options
if nargin < 5
    options = struct();
end
if ~isfield(options, 'max_iter'), options.max_iter = 100; end
if ~isfield(options, 'tol'), options.tol = 1e-6; end
if ~isfield(options, 'N_points'), options.N_points = 1000; end
if ~isfield(options, 'z_max'), options.z_max = 5*beam.sigma_z0; end

% Initialize
N_bunches = beam.N_bunches;
N_filled = sum(beam.fill_pattern);
I_bunch = beam.I0 / N_filled;

% Longitudinal coordinate grid
z = linspace(-options.z_max, options.z_max, options.N_points)';
dz = z(2) - z(1);

% Initialize bunch profiles (Gaussian)
lambda = cell(1, N_bunches);
phi_s = zeros(1, N_bunches);
for k = 1:N_bunches
    if beam.fill_pattern(k)
        lambda{k} = (I_bunch / (sqrt(2*pi) * beam.sigma_z0)) * ...
            exp(-0.5 * (z / beam.sigma_z0).^2);
    else
        lambda{k} = zeros(size(z));
    end
end

% Physical constants
c = 299792458;  % Speed of light [m/s]
e = 1.602176634e-19;  % Elementary charge [C]

% Outer iteration loop (for coupled bunches)
converged = false;
for iter = 1:options.max_iter

    lambda_old = lambda;
    phi_s_old = phi_s;

    % Update cavity voltages from beam loading
    update_cavity_voltages(beam, cavities, lambda, phi_s);

    % Loop over bunches
    for k = 1:N_bunches
        if ~beam.fill_pattern(k)
            continue;
        end

        % Inner Newton iteration for synchronous phase
        [phi_s(k), converged_newton] = solve_synchronous_phase(beam, ring, cavities, lambda{k}, z);

        if ~converged_newton
            warning('Newton iteration did not converge for bunch %d', k);
            converged = false;
            return;
        end

        % Compute total potential
        V_tot = compute_total_potential(z, phi_s(k), cavities, wake, lambda, k, ring);

        % Solve Haïssinski equation: lambda = lambda_0 * exp(-U(z) / (sigma_delta^2 * E0))
        U = -cumtrapz(z, e * V_tot);  % Potential energy [J]
        U = U - min(U);  % Reference to minimum

        lambda{k} = (I_bunch / c) * exp(-U / (beam.sigma_delta0^2 * beam.E0));

        % Normalize
        lambda{k} = lambda{k} / trapz(z, lambda{k}) * I_bunch / c;
    end

    % Check convergence
    max_change_lambda = 0;
    max_change_phi = max(abs(phi_s - phi_s_old));

    for k = 1:N_bunches
        if beam.fill_pattern(k)
            change = max(abs(lambda{k} - lambda_old{k})) / max(lambda{k});
            max_change_lambda = max(max_change_lambda, change);
        end
    end

    if max_change_lambda < options.tol && max_change_phi < options.tol
        converged = true;
        fprintf('Haïssinski solver converged in %d iterations\n', iter);
        break;
    end
end

if ~converged
    warning('Haïssinski solver did not converge after %d iterations', options.max_iter);
end

end

%% Helper functions

function update_cavity_voltages(beam, cavities, lambda, phi_s)
% Update cavity voltages accounting for beam loading

N_filled = sum(beam.fill_pattern);
I_bunch = beam.I0 / N_filled;

for c = 1:length(cavities)
    if strcmp(cavities(c).mode, 'passive')
        % Compute average synchronous phase of filled bunches
        phi_avg = mean(phi_s(beam.fill_pattern));

        % Compute form factor (assume point charge for simplicity)
        form_factor = 1;

        % Update cavity phasors
        cavities(c).compute_phasor_voltages(I_bunch, phi_avg);
    end
end
end

function [phi_s, converged] = solve_synchronous_phase(beam, ring, cavities, lambda, z)
% Solve for synchronous phase using Newton iteration
% Condition: Sum of voltage at synchronous particle = energy loss per turn

max_iter_newton = 20;
tol_newton = 1e-8;

% Initial guess
phi_s = 0;

c = 299792458;
e = 1.602176634e-19;

for iter = 1:max_iter_newton
    % Compute total RF voltage at phi_s
    V_rf_total = 0;
    dV_rf_total = 0;

    for c_idx = 1:length(cavities)
        cavity = cavities(c_idx);
        V_rf_total = V_rf_total + cavity.V_rf * sin(cavity.m * phi_s + cavity.phi_s);
        dV_rf_total = dV_rf_total + cavity.m * cavity.V_rf * cos(cavity.m * phi_s + cavity.phi_s);
    end

    % Newton step
    f = V_rf_total - ring.U0 / e;
    df = dV_rf_total;

    phi_s_new = phi_s - f / df;

    if abs(phi_s_new - phi_s) < tol_newton
        phi_s = phi_s_new;
        converged = true;
        return;
    end

    phi_s = phi_s_new;
end

converged = false;
warning('Newton iteration for synchronous phase did not converge');
end

function V_tot = compute_total_potential(z, phi_s, cavities, wake, lambda_all, k_current, ring)
% Compute total potential including RF and wake contributions

e = 1.602176634e-19;
c = 299792458;

% RF voltage
V_rf = zeros(size(z));
for c_idx = 1:length(cavities)
    cavity = cavities(c_idx);
    omega = 2*pi * cavity.m * cavity.f_rf;
    V_rf = V_rf + cavity.V_rf * sin(omega * z / c + cavity.m * phi_s + cavity.phi_s);
end

% Wake voltage (simplified - assume short range only from current bunch)
V_wake = wake.compute_wake_voltage(z, lambda_all{k_current});

V_tot = V_rf + V_wake;
end
