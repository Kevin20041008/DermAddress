# DermAddress

**Stable Skin-Surface Addressing for Longitudinal Skin Digital Twins**

DermAddress is a MATLAB research codebase for controlled computational experiments on stable skin-surface addressing. The current implementation builds a fixed triangular surface-element address system on a textured 3D human-surface model and evaluates whether the same spatial addresses can support local surface measurement, controlled longitudinal change, acquisition perturbation analysis, stable-address photometric normalization, and observation-quality-aware state updating.

This repository accompanies the manuscript:

> **From Stable Skin-Surface Addressing to Skin Digital Twins: A Hierarchical Conceptual Framework and Cross-Scale Computational Demonstration**

## Scope

The current code should be interpreted as a **controlled computational validation framework**, not as a clinically validated longitudinal digital-twin system.

It currently supports:

- textured OBJ audit and preprocessing;
- reusable geometry, texture, and surface-feature caches;
- stable triangular surface-element IDs;
- interactive selection of a fixed local reference target;
- controlled multiscale target expansion and contraction;
- three internal recovery strategies: **Blind**, **Prior**, and **Temporal**;
- 18 controlled acquisition perturbation conditions;
- stable-address-based photometric normalization;
- selective normalization using a fixed diagnostic gate;
- observation-quality variable \(Q\) under controlled occlusion;
- area-weighted 3D surface metrics and boundary-error analysis.

It does **not** currently provide:

- systematic real repeat-scan validation;
- a learned observation-quality estimator;
- a trained future-state prediction model;
- treatment-effect estimation or causal inference;
- a clinically calibrated biological exposure-response model.

## Requirements

Recommended environment:

- MATLAB R2022b or newer;
- sufficient RAM for high-resolution meshes;
- a textured OBJ surface model and corresponding texture image;
- Base MATLAB for the Stage-1 pipeline.

The multiscale and perturbation scripts are implemented without requiring the Statistics and Machine Learning Toolbox.

## Input data and configuration

The code expects a textured OBJ scan organized according to `sdt_config.m`.

The current configuration contains machine-specific example paths such as:

```matlab
cfg.dataRoot = 'D:/data';
cfg.workRoot = 'D:/skin_dt_work';
```

Before running the code, edit `sdt_config.m` and set:

```matlab
cfg.dataRoot
cfg.caseName
cfg.scanFolderName
cfg.objFolderName
cfg.scanBase
cfg.workRoot
```

Expected structure:

```text
<dataRoot>/
└── <caseName>/
    └── <scanFolderName>/
        └── OBJ/
            ├── <scanBase>.obj
            ├── <scanBase>.png
            ├── <scanBase>.mtl              # optional
            └── <scanBase>.obj.rcInfo       # optional
```

Raw data are treated as read-only. Generated caches, reports, figures, and experiment outputs are written under `cfg.workRoot`.

## Recommended repository layout

```text
DermAddress/
├── README.md
├── LICENSE
├── sdt_config.m
│
├── sdt_01_audit_dataset.m
├── sdt_02_build_reference_cache.m
├── sdt_03_verify_reference_cache.m
├── sdt_04_select_reference_target_v4_ram.m
│
├── sdt_08_build_multiscale_clean_cases.m
├── sdt_09_run_multiscale_recovery.m
├── sdt_10_evaluate_multiscale_clean.m
│
├── sdt_11_build_perturbation_pilot_150.m
├── sdt_12_run_perturbation_pilot_recovery.m
├── sdt_13_evaluate_perturbation_pilot_150.m
│
├── sdt_14_build_stable_address_normalization_pilot.m
├── sdt_15_run_selective_normalized_recovery.m
├── sdt_16_compare_selective_normalized_recovery.m
└── sdt_17_run_quality_q_occlusion_pilot.m
```

The older files

```text
sdt_04_select_reference_target.m
sdt_05_build_clean_followup.m
sdt_06_run_three_recovery_methods.m
sdt_07_evaluate_clean_150.m
```

belong to an earlier single-1.50x pilot workflow. They may be retained in a `legacy/` directory for development history, but they are not required for the recommended multiscale-to-perturbation pipeline below.

## Pipeline overview

```text
Dataset audit
    ↓
Reference cache construction
    ↓
Cache verification
    ↓
Reference target selection
    ↓
Six clean multiscale cases
    ↓
Blind / Prior / Temporal recovery
    ↓
Multiscale evaluation
    ↓
18 controlled acquisition perturbations
    ↓
Raw perturbation recovery
    ↓
Raw perturbation evaluation
    ↓
Stable-address photometric normalization
    ↓
Selective normalized recovery
    ↓
Raw-vs-normalized comparison
    ↓
Quality-Q occlusion experiment
```

## Step-by-step usage

Start MATLAB in the repository folder and ensure the code folder is on the MATLAB path.

### 0. Configure paths

Edit:

```matlab
sdt_config.m
```

Check the dataset root, case name, scan folder, scan basename, and output root.

### 1. Audit the dataset

```matlab
inventory = sdt_01_audit_dataset;
```

This step recursively inventories OBJ scans and checks matching textures, optional `.mtl` files, and optional RealityCapture `.rcInfo` metadata.

Typical outputs:

```text
_dataset_audit/
├── dataset_inventory.csv
└── dataset_inventory_report.txt
```

### 2. Build the reference-surface cache

```matlab
sdt_02_build_reference_cache;
```

This parses the selected textured OBJ and builds reusable caches including:

```text
geometry_cache.mat
texture_cache.mat
surface_feature_cache.mat
```

The surface-feature cache stores per-triangle information including triangle center, true 3D surface area, and RGB appearance.

### 3. Verify the cache

```matlab
summary = sdt_03_verify_reference_cache;
```

This performs a lightweight integrity check before the target and perturbation experiments, including face count, finite coordinates, positive-area checks, total surface area, spatial extent, and preview generation.

### 4. Select the fixed reference target

Use the RAM-based current implementation:

```matlab
target = sdt_04_select_reference_target_v4_ram;
```

The script:

1. displays a sampled textured 3D surface;
2. lets the user select a target center;
3. constructs a local tangent-plane neighborhood;
4. creates a fixed baseline target with a prescribed true 3D surface area;
5. stores stable FaceIDs used by downstream experiments.

The default baseline target area is:

```matlab
targetAreaCm2 = 0.20;
```

Recommended target regions are relatively smooth and exposed skin areas away from hair, eyes, lips, nostrils, clothing, and mesh boundaries.

## Clean multiscale experiment

### 5. Build six clean multiscale cases

```matlab
summaryTable = sdt_08_build_multiscale_clean_cases;
```

The six target-area multipliers are:

```text
0.75x
0.90x
1.10x
1.25x
1.50x
2.00x
```

The reference surface and stable FaceIDs remain unchanged. Only the target-support area changes. Areas are defined by the sum of true 3D triangle areas.

No acquisition perturbation is added at this stage.

### 6. Run Blind / Prior / Temporal recovery

```matlab
summaryTable = sdt_09_run_multiscale_recovery;
```

**Blind** uses only the current follow-up observation and a lesion-likeness score.

**Prior** uses the current observation together with the baseline target as a spatial prior. It does not force the entire baseline mask to remain positive, so both shrinkage and growth are permitted.

**Temporal** uses the baseline state and the baseline-to-follow-up color-change field to identify additions and removals:

```text
add    = changed & previously background & currently lesion-like
remove = changed & previously lesion     & currently background-like
```

with the final state conceptually defined as:

```text
final = (baseline | add) & ~remove
```

These three strategies are **internal mechanism comparisons**, not external state-of-the-art benchmarks.

### 7. Evaluate the clean multiscale cases

```matlab
resultsTable = sdt_10_evaluate_multiscale_clean;
```

Reported metrics include:

- predicted 3D surface area;
- relative area error;
- area-weighted Dice;
- area-weighted Jaccard;
- area-weighted recall;
- area-weighted precision;
- different-face count (XOR);
- symmetric mean boundary distance;
- runtime.

This experiment is intended as a clean sanity/consistency test rather than evidence of superiority under realistic acquisition variation.

## Controlled acquisition perturbation experiment

### 8. Build the 18 perturbation conditions

```matlab
summaryTable = sdt_11_build_perturbation_pilot_150;
```

The target state is fixed at the clean 1.50x case.

Six perturbation families are generated:

```text
brightness
gamma
color_drift
gaussian_noise
blur
occlusion
```

Each family contains:

```text
mild
moderate
severe
```

for a total of:

```text
6 × 3 = 18 controlled observations
```

The ground-truth FaceIDs and true surface area do not change; only the observed follow-up RGB is perturbed.

### 9. Run recovery on all 18 perturbations

```matlab
summaryTable = sdt_12_run_perturbation_pilot_recovery;
```

For each condition, the code runs Blind, Prior, and Temporal recovery.

The recovery procedure:

- does not use the GT mask to construct predictions;
- does not use perturbation-family labels;
- does not use perturbation-severity labels.

### 10. Evaluate raw perturbation recovery

```matlab
resultsTable = sdt_13_evaluate_perturbation_pilot_150;
```

This evaluates:

```text
18 perturbations × 3 methods = 54 recovery results
```

Outputs include the full case-by-method metrics table, method summaries, family summaries, severe-condition summaries, and preview figures for Dice and area error.

## Stable-address photometric normalization

### 11. Build normalization estimates

```matlab
normalizationSummary = sdt_14_build_stable_address_normalization_pilot;
```

Stable FaceIDs provide correspondence between baseline and perturbed observations.

For each RGB channel \(c\), the code fits an affine correction:

```text
baseline_c ≈ a_c × current_c + b_c
```

using stable calibration faces spatially separated from the target.

A two-pass trimmed least-squares procedure removes the largest residuals before refitting.

Important:

- target GT masks are not used to estimate normalization parameters;
- perturbation family/severity is not used by the fit;
- synthetic occlusion masks are not used to estimate the photometric correction.

### 12. Run selective normalized recovery

```matlab
summaryTable = sdt_15_run_selective_normalized_recovery;
```

Normalization is applied only when a fixed diagnostic gate is satisfied.

The current locked pilot gate is:

```text
median residual before >= 5
residual ratio after/before <= 0.25
RGB channel scales in [0.55, 2.00]
maximum absolute offset <= 100
```

If the gate fails, the raw perturbed observation is used.

The gate does not use perturbation family, perturbation severity, or GT mask.

### 13. Compare raw and selectively normalized recovery

```matlab
comparison = sdt_16_compare_selective_normalized_recovery;
```

This compares case-by-case:

```text
raw perturbation recovery
vs.
selective stable-address-normalized recovery
```

using the same ground truth and the same area-weighted metrics.

The current experiment remains a single-reference-surface controlled perturbation pilot; improvements should therefore be interpreted as evidence for the computational mechanism rather than final generalizable performance.

## Observation-quality Q experiment

### 14. Run the controlled occlusion-quality experiment

```matlab
summaryTable = sdt_17_run_quality_q_occlusion_pilot;
```

This experiment evaluates whether the system can distinguish:

```text
unreliable / occluded observation
```

from:

```text
biological disappearance
```

under known stable surface addresses.

For this controlled experiment:

```text
Q_j = 1   reliable / visible
Q_j = 0   synthetically occluded / unavailable
```

The occlusion mask is known from the synthetic perturbation generator and is therefore an **oracle quality mask**.

Important:

- \(Q\) is not lesion ground truth;
- \(Q\) is not learned;
- \(Q\) is not claimed to be a deployable clinical quality estimator.

On \(Q=0\) faces, the previous state is carried forward internally and the address is explicitly treated as unavailable rather than as a correctly observed current state.

Primary evaluation includes both:

1. accuracy on the reliable region; and
2. coverage lost by excluding unreliable observations.

Full-surface Dice is used only as a secondary diagnostic.

## Main output folders

With the default Stage-1 structure, generated files are placed under:

```text
<workRoot>/
└── <caseName>/
    └── <scanBase>/
        ├── cache/
        ├── reports/
        ├── figures/
        └── stage1/
            ├── reference_target/
            ├── multiscale_clean/
            ├── multiscale_recovery_clean/
            ├── multiscale_evaluation_clean/
            ├── perturbation_pilot_150/
            ├── perturbation_recovery_pilot_150/
            ├── perturbation_evaluation_pilot_150/
            ├── stable_address_normalization_pilot_150/
            ├── selective_normalized_recovery_pilot_150/
            ├── selective_normalized_evaluation_pilot_150/
            └── quality_q_occlusion_pilot_150/
```

## Minimal recommended run sequence

After configuring `sdt_config.m`, run:

```matlab
sdt_01_audit_dataset;
sdt_02_build_reference_cache;
sdt_03_verify_reference_cache;
sdt_04_select_reference_target_v4_ram;

sdt_08_build_multiscale_clean_cases;
sdt_09_run_multiscale_recovery;
sdt_10_evaluate_multiscale_clean;

sdt_11_build_perturbation_pilot_150;
sdt_12_run_perturbation_pilot_recovery;
sdt_13_evaluate_perturbation_pilot_150;

sdt_14_build_stable_address_normalization_pilot;
sdt_15_run_selective_normalized_recovery;
sdt_16_compare_selective_normalized_recovery;

sdt_17_run_quality_q_occlusion_pilot;
```

## Legacy single-1.50x pilot

The following scripts implement an earlier standalone 1.50x clean pilot:

```matlab
sdt_05_build_clean_followup;
sdt_06_run_three_recovery_methods;
sdt_07_evaluate_clean_150;
```

They are useful for development history or debugging, but are redundant with the later multiscale pipeline because the multiscale experiment already includes a clean 1.50x case.

For a clean public repository, they can be moved to:

```text
legacy/
```

## Reproducibility notes

- Stable surface FaceIDs are kept fixed within a reference surface.
- Surface area is always computed from the true 3D triangular surface elements.
- Multiscale conditions are controlled changes around the same reference target and should not be interpreted as independent biological samples.
- The 18 perturbation observations are generated from the same fixed 1.50x target state.
- Blind, Prior, and Temporal are internal recovery strategies used to analyze the addressing mechanism.
- The quality-aware occlusion experiment does not recover hidden regions; it prevents unavailable observations from being interpreted as biological disappearance.

## Data availability

The code does not grant permission to redistribute any third-party or restricted human-surface data.

Users must ensure that they have authorization to use the OBJ models and texture files supplied to the pipeline.

For public release, it is recommended to provide either a redistributable example surface or synthetic example data compatible with the pipeline.

## Citation

If you use this code, please cite the accompanying manuscript:

```bibtex
@article{DermAddress2026,
  title   = {From Stable Skin-Surface Addressing to Skin Digital Twins:
             A Hierarchical Conceptual Framework and Cross-Scale
             Computational Demonstration},
  author  = {Xiao, Mengqiu and Li, Jiaming and Su, Fengping},
  year    = {2026},
  note    = {Manuscript}
}
```

Update the citation metadata after publication.

## License

The source code may be released under the MIT License.

The software license applies to the source code only and does not override privacy, licensing, or redistribution restrictions associated with the input human-surface models or textures.

## Disclaimer

This repository is intended for research and methodological validation.

It is not a medical device and is not intended for clinical diagnosis, treatment recommendation, or autonomous medical decision-making.
