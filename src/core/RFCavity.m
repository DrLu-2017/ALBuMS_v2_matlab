classdef RFCavity < handle
    % RFCavity - Class for RF cavity (main or harmonic)
    %
    % References:
    % [1] Bosch et al., Phys. Rev. ST Accel. Beams 4, 074401 (2001)
    % [2] Gamelin & Yamamoto, IPAC'21, MOPAB069 (2021)

    properties
        % Cavity type
        cavity_type  % 'main' or 'harmonic'
        mode        % 'active' or 'passive'
        material    % 'NC' (normal conducting) or 'SC' (superconducting)

        % RF parameters
        f_rf        % RF frequency [Hz]
        h           % Harmonic number (relative to revolution frequency)
        m           % Harmonic multiplier (for harmonic cavities, e.g., 3 or 4)

        % Voltage and phase
        V_rf        % Cavity voltage amplitude [V]
        phi_s       % Synchronous phase [rad]

        % Cavity impedance parameters
        R_s         % Shunt impedance [Ohm]
        Q_0         % Unloaded quality factor
        Q_L         % Loaded quality factor

        % Detuning
        f_res       % Resonance frequency [Hz]
        detuning    % Detuning = f_res - m*f_rf [Hz]
        psi         % Tuning angle [rad]

        % Beam loading (phasor representation)
        V_gen       % Generator voltage phasor [V]
        V_beam      % Beam-induced voltage phasor [V]
        V_cav       % Total cavity voltage phasor [V]
    end

    methods
        function obj = RFCavity(cavity_type, mode, varargin)
            % Constructor
            % Usage: cavity = RFCavity('harmonic', 'passive', 'f_rf', 352e6, 'm', 3)

            obj.cavity_type = cavity_type;
            obj.mode = mode;

            % Parse parameters
            p = inputParser;
            addParameter(p, 'f_rf', 352e6, @isnumeric);
            addParameter(p, 'h', 416, @isnumeric);
            addParameter(p, 'm', 1, @isnumeric);
            addParameter(p, 'V_rf', 1.4e6, @isnumeric);
            addParameter(p, 'phi_s', 0, @isnumeric);
            addParameter(p, 'R_s', 20e6, @isnumeric);
            addParameter(p, 'Q_0', 34000, @isnumeric);
            addParameter(p, 'Q_L', 6000, @isnumeric);
            addParameter(p, 'material', 'NC', @ischar);
            addParameter(p, 'detuning', 0, @isnumeric);
            parse(p, varargin{:});

            obj.f_rf = p.Results.f_rf;
            obj.h = p.Results.h;
            obj.m = p.Results.m;
            obj.V_rf = p.Results.V_rf;
            obj.phi_s = p.Results.phi_s;
            obj.R_s = p.Results.R_s;
            obj.Q_0 = p.Results.Q_0;
            obj.Q_L = p.Results.Q_L;
            obj.material = p.Results.material;
            obj.detuning = p.Results.detuning;

            % Compute resonance frequency and tuning angle
            obj.f_res = obj.m * obj.f_rf + obj.detuning;
            obj.compute_tuning_angle();
        end

        function compute_tuning_angle(obj)
            % Compute tuning angle from detuning
            % tan(psi) = 2*Q_L*detuning/f_res

            obj.psi = atan(2 * obj.Q_L * obj.detuning / obj.f_res);
        end

        function V_b = compute_beam_voltage(obj, I_bunch, form_factor)
            % Compute beam-induced voltage in passive cavity
            % V_beam = 2 * I_bunch * R_s * form_factor * cos(psi)
            %
            % Inputs:
            %   I_bunch: Bunch current [A]
            %   form_factor: Bunch form factor at cavity frequency
            % Output:
            %   V_b: Beam-induced voltage amplitude [V]

            if nargin < 3
                form_factor = 1;  % Point charge approximation
            end

            V_b = 2 * I_bunch * obj.R_s * form_factor * cos(obj.psi);
        end

        function compute_phasor_voltages(obj, I_bunch, phi_bunch)
            % Compute voltage phasors for beam loading
            % Beam phasor: V_beam = -I * R / Q * (f_res/detuning) * sin(psi) * exp(i*phi_bunch)
            % For passive cavity: V_gen = 0
            % Total: V_cav = V_gen + V_beam

            % Beam-induced voltage phasor
            if strcmp(obj.mode, 'passive')
                obj.V_beam = -1i * I_bunch * obj.R_s / obj.Q_L * ...
                    (obj.f_res / obj.detuning) * sin(obj.psi) * exp(1i * phi_bunch);
                obj.V_gen = 0;
            else
                % Active cavity: need generator voltage for desired V_rf and phi_s
                V_desired = obj.V_rf * exp(1i * obj.phi_s);
                obj.V_beam = -1i * I_bunch * obj.R_s / obj.Q_L * ...
                    (obj.f_res / obj.detuning) * sin(obj.psi) * exp(1i * phi_bunch);
                obj.V_gen = V_desired - obj.V_beam;
            end

            obj.V_cav = obj.V_gen + obj.V_beam;

            % Update V_rf and phi_s from phasor
            obj.V_rf = abs(obj.V_cav);
            obj.phi_s = angle(obj.V_cav);
        end

        function detune_opt = optimize_detuning_for_flat_potential(obj, beam, ring)
            % Find optimal detuning for near-flat potential condition
            % Condition: alpha_1 = dV_tot/dt ≈ 0 at bunch center
            %
            % For passive HC: detune_opt ≈ I0*R_s/(Q_L*m*f_rf*V_main^2)

            detune_opt = beam.I0 * obj.R_s / (obj.Q_L * obj.m * obj.f_rf * obj.V_rf^2);
        end
    end
end
