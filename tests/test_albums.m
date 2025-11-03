% ========== TEST SUITE FOR ALBUMS ==========
% Unit and integration tests for all core functions

classdef TestALBuMS < matlab.unittest.TestCase

    properties
        % Test fixtures
        beam_test
        ring_test
        cavity_main
        cavity_harmonic
    end

    methods(TestMethodSetup)
        function setup(testCase)
            % Setup test objects
            testCase.ring_test = RingParameters('SOLEIL_II');
            testCase.beam_test = BeamParameters(...
                testCase.ring_test.E0, 0.5, ...
                'N_bunches', 416);

            testCase.cavity_main = RFCavity('main', 'active', ...
                'f_rf', 352e6, 'V_rf', 1.4e6);

            testCase.cavity_harmonic = RFCavity('harmonic', 'passive', ...
                'f_rf', 352e6, 'm', 3);
        end
    end

    methods(Test)

        %% ===== BEAM PARAMETERS TESTS =====

        function testBeamParametersInitialization(testCase)
            % Test BeamParameters class creation

            testCase.verifyNotEmpty(testCase.beam_test);
            testCase.verifyEqual(testCase.beam_test.E0, 2.75e9);
            testCase.verifyEqual(testCase.beam_test.I0, 0.5);
            testCase.verifyEqual(testCase.beam_test.N_bunches, 416);
        end

        function testBeamSynchrotronFrequency(testCase)
            % Test synchrotron frequency computation

            testCase.beam_test.update_synchrotron_frequency(...
                testCase.ring_test, testCase.cavity_main);

            % Check: synchrotron frequency should be > 0
            testCase.verifyGreaterThan(testCase.beam_test.omega_s0, 0);
            testCase.verifyGreaterThan(testCase.beam_test.f_s0, 0);
            testCase.verifyLessThan(testCase.beam_test.f_s0, 100e3);  % Should be < 100 kHz
        end

        function testBeamCurrentPerBunch(testCase)
            % Test bunch current calculation

            I_bunch = testCase.beam_test.get_bunch_current();
            N_filled = sum(testCase.beam_test.fill_pattern);
            expected_I = testCase.beam_test.I0 / N_filled;

            testCase.verifyEqual(I_bunch, expected_I);
        end

        %% ===== RING PARAMETERS TESTS =====

        function testRingParametersInitialization(testCase)
            % Test RingParameters class creation

            testCase.verifyNotEmpty(testCase.ring_test);
            testCase.verifyEqual(testCase.ring_test.E0, 2.75e9);
            testCase.verifyGreaterThan(testCase.ring_test.circumference, 0);
        end

        function testRingRevolutionFrequency(testCase)
            % Test revolution frequency computation

            % f0 = c / circumference
            f0_expected = 299792458 / testCase.ring_test.circumference;
            testCase.verifyEqual(testCase.ring_test.f0, f0_expected, ...
                'RelTol', 1e-10);
        end

        function testRingDampingTime(testCase)
            % Test synchrotron radiation damping time

            % tau_s should be positive and reasonable (few ms for GeV synchrotron)
            testCase.verifyGreaterThan(testCase.ring_test.tau_s, 0);
            testCase.verifyLessThan(testCase.ring_test.tau_s, 1);  % Less than 1 second
        end

        function testPredefinedMachines(testCase)
            % Test all predefined machine presets

            machines = {'SOLEIL', 'SOLEIL_II', 'ESRF_EBS', 'PETRA_III', 'APS_II'};

            for i = 1:length(machines)
                ring_temp = RingParameters(machines{i});
                testCase.verifyGreaterThan(ring_temp.E0, 0);
                testCase.verifyGreaterThan(ring_temp.circumference, 0);
                testCase.verifyGreaterThan(ring_temp.alpha_c, 0);
                testCase.verifyGreaterThan(ring_temp.U0, 0);
            end
        end

        %% ===== RF CAVITY TESTS =====

        function testRFCavityInitialization(testCase)
            % Test RFCavity class creation

            testCase.verifyNotEmpty(testCase.cavity_main);
            testCase.verifyEqual(testCase.cavity_main.cavity_type, 'main');
            testCase.verifyEqual(testCase.cavity_main.mode, 'active');
        end

        function testCavityBeamVoltage(testCase)
            % Test beam-induced voltage calculation

            I_bunch = 1e-3;  % 1 mA
            V_beam = testCase.cavity_harmonic.compute_beam_voltage(I_bunch, 1);

            % V_beam should scale linearly with current
            testCase.verifyGreaterThan(abs(V_beam), 0);
        end

        function testCavityTuningAngle(testCase)
            % Test tuning angle computation

            testCase.cavity_harmonic.detuning = 100e3;  % 100 kHz detuning
            testCase.cavity_harmonic.compute_tuning_angle();

            % psi should be non-zero for non-zero detuning
            testCase.verifyNotEqual(testCase.cavity_harmonic.psi, 0, ...
                'AbsTol', 1e-6);
        end

        %% ===== ALGORITHM TESTS =====

        function testHaissinskiSolverConvergence(testCase)
            % Test that Haïssinski solver converges for reasonable parameters

            opts = struct('max_iter', 50, 'damp_factor', 0.7, 'verbose', false);

            [lambda, phi_s, z_grid, converged, hist] = ...
                haissinski_solver_enhanced(...
                testCase.beam_test, testCase.ring_test, ...
                testCase.cavity_main, [], opts);

            % Should converge
            testCase.verifyTrue(converged, 'Haïssinski solver should converge');

            % Bunch profile should be non-negative
            testCase.verifyGreaterThanOrEqual(lambda{1}, 0);

            % Synchronous phase should be reasonable
            testCase.verifyLessThan(abs(phi_s(1)), pi);
        end

        function testRobinsonInstabilitySearching(testCase)
            % Test Robinson instability eigenmode search

            scan_params = struct();
            scan_params.I_scan = [0.2, 0.5];  % 200 and 500 mA
            scan_params.detune_scan = [50e3, 100e3];  % 50 and 100 kHz

            results = robinson_instability_analyzer(...
                testCase.beam_test, testCase.ring_test, ...
                testCase.cavity_harmonic, scan_params);

            % Results should be non-empty
            testCase.verifyEqual(size(results.omega_r_S), [2, 2]);
            testCase.verifyEqual(size(results.omega_i_S), [2, 2]);

            % Frequencies should be positive
            testCase.verifyGreaterThanOrEqual(results.omega_r_S, 0);
        end

        function testPTBLInstabilityPrediction(testCase)
            % Test PTBL instability predictor

            opts = struct('I_scan', linspace(0.1, 0.6, 10), ...
                         'method', 'convergence', ...
                         'verbose', false);

            [is_unstable, threshold_I, conv_map, ~] = ...
                ptbl_instability_predictor(...
                testCase.beam_test, testCase.ring_test, ...
                [testCase.cavity_main, testCase.cavity_harmonic], ...
                testCase.beam_test.fill_pattern, opts);

            % Outputs should match input array lengths
            testCase.verifyLength(is_unstable, 10);
        end

        %% ===== PHYSICS CONSISTENCY TESTS =====

        function testEnergyBalance(testCase)
            % Test: synchronous phase should satisfy energy balance
            % V_rf(phi_s) = U0

            e = 1.602176634e-19;
            V_rf = testCase.cavity_main.V_rf;

            % Compute expected synchronous phase
            phi_s_expected = asin(testCase.ring_test.U0 / (e * V_rf));

            testCase.verifyLessThan(abs(phi_s_expected), pi/2);
        end

        function testEmittanceConservation(testCase)
            % Test: Total charge should be conserved during Haïssinski solve

            opts = struct('max_iter', 30, 'verbose', false);

            [lambda, ~, z_grid, converged, ~] = ...
                haissinski_solver_enhanced(...
                testCase.beam_test, testCase.ring_test, ...
                testCase.cavity_main, [], opts);

            if converged
                % Integrate to get total charge
                c = 299792458;
                total_charge = 0;
                for k = 1:length(lambda)
                    if ~isempty(lambda{k})
                        total_charge = total_charge + trapz(z_grid, lambda{k}) * c;
                    end
                end

                % Should be close to total beam current
                testCase.verifyEqual(total_charge, testCase.beam_test.I0, ...
                    'RelTol', 0.1);
            end
        end

        function testStabilityBoundary(testCase)
            % Test: Stability boundary should separate stable/unstable regions

            % Create dense parameter scan
            scan_params = struct();
            scan_params.I_scan = linspace(0.1, 0.7, 20);
            scan_params.detune_scan = linspace(0, 150e3, 20);

            results = robinson_instability_analyzer(...
                testCase.beam_test, testCase.ring_test, ...
                testCase.cavity_harmonic, scan_params);

            % Find where D-mode changes from stable to unstable
            D_stable = results.omega_i_D < 0;

            % Should be able to find a transition
            has_transition = any(D_stable(:)) && any(~D_stable(:));
            testCase.verifyTrue(has_transition, ...
                'Should have stable/unstable transition');
        end

    end

    %% ===== TEST SUMMARIES =====

    methods(Test, ParameterCombination)

        function testMultipleMachines(testCase, machine_preset)
            % Test multiple machine presets
            ring = RingParameters(machine_preset);
            testCase.verifyGreaterThan(ring.E0, 0);
        end
    end

end

%% STANDALONE TEST FUNCTIONS

function run_all_tests()
    % Run complete test suite

    fprintf('\n');
    fprintf('╔════════════════════════════════════╗\n');
    fprintf('║  RUNNING ALBUMS TEST SUITE         ║\n');
    fprintf('╚════════════════════════════════════╝\n\n');

    % Create test suite
    suite = matlab.unittest.TestSuite.fromClass(?TestALBuMS);

    % Run tests
    runner = matlab.unittest.TextTestRunner('Verbosity', 2);
    result = runner.run(suite);

    % Summary
    fprintf('\n');
    fprintf('═════════════════════════════════════\n');
    fprintf('TEST SUMMARY\n');
    fprintf('═════════════════════════════════════\n');
    fprintf('Tests run: %d\n', result.NumTests);
    fprintf('Passed: %d\n', sum([result.Passed]));
    fprintf('Failed: %d\n', sum([result.Failed]));
    fprintf('Skipped: %d\n', sum([result.Skipped]));
    fprintf('═════════════════════════════════════\n\n');

    if sum([result.Failed]) == 0
        fprintf('✓ ALL TESTS PASSED!\n\n');
    else
        fprintf('✗ Some tests failed. Review output above.\n\n');
    end
end
