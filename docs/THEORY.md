# ALBuMS MATLAB - Complete Physics Theory Guide

## 1. Longitudinal Beam Dynamics Fundamentals

### 1.1 Synchrotron Motion

Particles oscillate longitudinally around the synchronous phase due to RF focusing:

$$\ddot{z} + \omega_s^2 z = 0$$

where the synchrotron frequency is:

$$\omega_s = \sqrt{\frac{h e V_{RF} \cos(\phi_s) \alpha_c}{2\pi E_0 m c^2}}$$

**Parameters:**
- $h$ = harmonic number (buckets per revolution)
- $V_{RF}$ = RF voltage [V]
- $\phi_s$ = synchronous phase [rad]
- $\alpha_c$ = momentum compaction factor
- $E_0$ = beam energy [eV]

---

## 2. Equilibrium Solutions - Haïssinski Equation

### 2.1 Single RF Cavity

The longitudinal density distribution reaches equilibrium when:

$$\lambda(z) = \lambda_0 \exp\left(-\frac{U(z)}{\sigma_\delta^2 E_0}\right)$$

where:
- $U(z)$ = RF potential + wake potential
- $\sigma_\delta$ = natural energy spread

### 2.2 Multiple RF Cavities

For main cavity + harmonic cavities:

$$U(z) = -\sum_{j=1}^{N_{cav}} V_{RF,j} \int_{-\infty}^{z} \sin(\phi_j(z')) dz' + U_{wake}(z)$$

**Solving Algorithm (Newton Iteration):**

1. Initialize: $\lambda^{(0)} = $ Gaussian
2. For $n = 0, 1, 2, ...$:
   - Compute synchronous phases: $\phi_s$ from energy balance
   - Compute cavity voltages from beam loading
   - Solve potential: $U_{tot}(z) = U_{RF} + U_{wake}$
   - Update profile: $\lambda^{(n+1)} = \lambda_0 \exp(-U_{tot}/\sigma_\delta^2 E_0)$
   - Check convergence: $|\lambda^{(n+1)} - \lambda^{(n)}| < \epsilon$

**Implemented in:** `haissinski_solver_enhanced.m`

---

## 3. Robinson Instability Analysis

### 3.1 Modified Robinson Equation

Stability of coupled-bunch modes:

$$(\Omega + i\gamma)^2 - \omega_s^2 + Z_{term} = 0$$

where:
- $\Omega$ = complex eigenfrequency
- $\gamma$ = synchrotron radiation damping rate = $1/\tau_s$
- $Z_{term}$ = impedance contribution

**Impedance term:**

$$Z_{term} = -i\frac{\omega_0 I_0 \alpha_c}{2\pi E_0 / e} \left[Z_{||}(m\omega_0) - Z_{||}(m\omega_0 + \Omega)\right]$$

### 3.2 Harmonic Cavity Impedance

For a fundamental resonance:

$$Z_{||}(\omega) = \frac{R_s}{1 + iQ_L\left(\frac{\omega}{\omega_c} - \frac{\omega_c}{\omega}\right)}$$

where:
- $R_s$ = shunt impedance [Ω]
- $Q_L$ = loaded quality factor
- $\omega_c$ = cavity resonance frequency

### 3.3 Mode Classification

**S-mode (Synchrotron):**
- Oscillates near $\Omega \approx \omega_s$
- Synchrotron radiation **damped**
- Generally stable

**D-mode (Detuning):**
- Oscillates near detuning frequency
- Can be **anti-damped** for passive superconducting cavities!
- Critical instability for PSHC systems

**Key Finding:** D-mode can be unstable even with positive damping due to impedance coupling!

**Implemented in:** `robinson_instability_analyzer.m`

---

## 4. PTBL - Periodic Transient Beam Loading Instability

### 4.1 Physical Mechanism

PTBL (also called Mode-1 instability) is a zero-frequency instability where:
- All bunches oscillate **in phase** with same coherent frequency
- Causes non-convergence of Haïssinski equilibrium
- Resistant to Landau damping
- "Sawtooth" pattern in phase space

### 4.2 Prediction Methods

**Method 1: Convergence Failure**
```
IF Haïssinski solver fails to converge
    THEN PTBL instability likely present
    THRESHOLD: Current where convergence fails
END
```

**Method 2: Mode-1 Perturbation**
- Apply initial phase perturbation: $\delta\phi(k) = A \sin(2\pi k/N_b)$
- Track amplitude: $A(n) = \sqrt{(\Sigma \delta\phi)^2}$
- Compute growth rate: $\lambda = \ln(A_n/A_{n-1})$
- If $\lambda > 0$ → Unstable

### 4.3 Stability Criterion

For passive harmonic cavities, PTBL threshold increases with:
- Higher harmonic cavity voltage
- Larger detuning
- Higher quality factor Q

**Implemented in:** `ptbl_instability_predictor.m`

---

## 5. Beam Loading Effects

### 5.1 Transient Beam Loading

Voltage induced by bunch i on cavity j at later time t:

$$V_{beam}(t) = 2 R_s I_b \sin(\psi) \exp(-t/\tau_d)$$

where:
- $\psi$ = tuning angle (related to detuning)
- $\tau_d = 2Q_L/\omega_c$ = damping time

### 5.2 Phasor Representation

Cavity voltage (steady-state):

$$\vec{V}_{cavity} = \vec{V}_{gen} + \vec{V}_{beam}$$

**Beam-induced voltage phasor:**

$$V_{beam} = -i\frac{I_b R_s}{Q_L} \left(\frac{\omega_c}{\Delta\omega}\right) \sin(\psi) e^{i\phi}$$

where $\Delta\omega$ = detuning

**Implemented in:** `RFCavity.m` compute_phasor_voltages() method

---

## 6. Synchrotron Radiation Damping

### 6.1 Energy Loss Per Turn

$$U_0 = \frac{C_\gamma (E[\text{GeV}])^4}{2\pi \rho^3[\text{m}]}$$

where $C_\gamma = 8.85 \times 10^{-5}$ m/GeV³

### 6.2 Damping Time

Energy damping time (longitudinal):

$$\tau_s = \frac{2 E}{U_0} \frac{1}{\omega_0} \frac{\text{Partition}}{1}$$

Typically: $\tau_s \sim 5-20$ ms for GeV synchrotrons

### 6.3 Damping in Robinson Equation

Synchrotron radiation introduces damping term:

$$-2i\Omega \gamma = -\frac{2i\Omega}{\tau_s}$$

**Key Effect:** For D-mode with certain impedances, positive damping can actually drive instability (anti-damping effect)!

---

## 7. Touschek Scattering Lifetime

### 7.1 Lifetime Formula

Touschek (intrabeam scattering) is dominant loss mechanism:

$$\tau_{Touschek} = \frac{8\pi}{C_\gamma} \frac{E^3}{r_e^2 c I \rho^2} f(\Delta p/p, \sigma_\delta)$$

where:
- $r_e$ = classical electron radius = $2.818 \times 10^{-15}$ m
- $I$ = beam current [A]
- $\rho$ = bending radius [m]
- $f()$ = form factor depending on momentum acceptance and energy spread

### 7.2 Momentum Acceptance

Provides energy spread accommodation:

$$\frac{\Delta p}{p} = \sqrt{\frac{2 U_0}{\pi h \alpha_c E_0}}$$

**Better harmonic cavity → larger $\Delta p/p$ → longer lifetime!**

**Implemented in:** `optimize_cavity_parameters.m` touschek_lifetime_objective()

---

## 8. Numerical Algorithms

### 8.1 Newton-Raphson for Haïssinski

```
FUNCTION haissinski_solve(beam, ring, cavities)
    lambda_old = gaussian_initial_guess()
    
    FOR iteration = 1 TO max_iter
        phi_s = solve_rf_balance(cavities)              ! Newton-Raphson
        V_total = compute_potential(z, cavities, wake)
        lambda_new = lambda_0 * exp(-V_total / E_thermal)
        
        IF ||lambda_new - lambda_old|| < tol
            RETURN lambda_new, phi_s, CONVERGED
        END
        
        lambda_old = damp * lambda_new + (1-damp) * lambda_old
    END
    
    RETURN FAILED
END
```

### 8.2 Eigenvalue Search for Robinson

```
FUNCTION robinson_eigenmode(I0, omega_c, R_s, Q_L, detuning)
    
    ! Define 2D search grid in complex Omega plane
    FOR omega_r IN [range]
        FOR omega_i IN [range]
            Omega = omega_r + i*omega_i
            g(Omega) = (Omega + i*gamma)^2 - omega_s^2 + Z_term(Omega)
            error(omega_r, omega_i) = |g(Omega)|
        END
    END
    
    ! Find minimum error
    [omega_r_opt, omega_i_opt] = find_minimum(error)
    
    RETURN omega_r_opt + i*omega_i_opt
END
```

---

## 9. Machine Parameters - SOLEIL II Example

### 9.1 Ring Parameters

| Parameter | Value | Unit |
|-----------|-------|------|
| Beam energy | 2.75 | GeV |
| Circumference | 354.1 | m |
| Revolution frequency | 846.8 | kHz |
| Momentum compaction | 9.4×10⁻⁵ | - |
| Energy loss/turn | 682 | keV |
| SR damping time (sy) | 11.9 | ms |

### 9.2 RF System

**Main Cavity (352 MHz):**
- Harmonic number: 416
- Voltage: 1.4 MV
- Shunt impedance: 19.6 MΩ
- Q-loaded: 6000
- Type: Normal conducting

**3rd Harmonic Cavity (1056 MHz):**
- Harmonic multiplier: 3
- Shunt impedance: 900 MΩ (superconducting)
- Q-loaded: 10⁸
- Type: Passive superconducting

### 9.3 Typical Operating Point

- Beam current: 500 mA
- Bunch lengthening: ~15 ps (vs 9.2 ps natural)
- Momentum acceptance: ±1.2% (natural: ±0.1%)
- Lifetime: ~20 hours (Touschek)

---

## 10. Stability Criteria

### 10.1 Robinson Stability

**Necessary conditions:**
- Both S-mode and D-mode: $\text{Im}(\Omega) < 0$
- Detuning range: typically 50-200 kHz for PSHC
- Current range: stable up to 500-600 mA at optimal detuning

### 10.2 PTBL Stability

**Indicator:** Haïssinski solver convergence
- If converges: Stable
- If doesn't converge: PTBL unstable
- Threshold: ~500-600 mA for optimal HC tuning

### 10.3 Momentum Acceptance

**Requirement:** $\Delta p/p > 3-5 \times \sigma_\delta$

For SOLEIL II:
- Natural $\sigma_\delta$ = 0.1% = 0.001
- Need $\Delta p/p > 0.3$-0.5% (3-5 sigma)
- HC can achieve: $\Delta p/p \sim 1$-1.2%

---

## 11. Performance Scaling

### 11.1 Computation Time vs Problem Size

| Parameter | Effect | Scaling |
|-----------|--------|---------|
| N_bunches | Equilibrium solving | O(N) |
| N_z_points | Gridding | O(N) |
| I_scan points | Robinson scan | O(N) |
| Parameter combinations | Optimization | Exponential |

### 11.2 Vectorization Impact

**Loop-based:** ~5-10 seconds per Robinson scan
**Vectorized:** ~0.1-0.2 seconds per scan
**Speedup:** 50-100×

**With parallelization (4 cores):**
- Expected speedup: 3-3.5× (not perfect due to memory)
- 50×100 Robinson scan: 30-60 seconds

---

## References

[1] Bosch, R. A., Kleman, K. J., & Bisognano, J. J. (2001). "Robinson instabilities with a higher-harmonic cavity." Physical Review Special Topics-Accelerators and Beams, 4(7), 074401.

[2] He, Z., et al. (2023). "Mode-zero Robinson instability in the presence of passive superconducting harmonic cavities." Physical Review Accelerators and Beams, 26(6), 064403.

[3] He, Z., et al. (2024). "Analytic formulas for the D-mode Robinson instability." Physical Review Accelerators and Beams, 27(6), 064402.

[4] Gamelin, A., & Yamamoto, N. (2021). "Equilibrium bunch density distribution with multiple active and passive RF cavities." IPAC'21, MOPAB069.

[5] Alves, M. B., & de Sá, F. H. (2023). "Equilibrium of longitudinal bunch distributions in electron storage rings with arbitrary impedance sources." Physical Review Accelerators and Beams, 26(9), 094402.

[6] Wiedemann, H. (2015). Particle Accelerator Physics (3rd ed.). Springer.

[7] Chao, A. W. (1993). Physics of Collective Beam Instabilities in High-Energy Accelerators. Wiley.
