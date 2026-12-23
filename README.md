# Si interatomic potential speed benchmark

Times ChIMES (direct and SVD-4|2), SW, Tersoff, GAP-18, MTP, ACE and MACE-MP-0 on one CPU node, using the same
silicon cell for every potential. Use it as a fixed reference point for model acceleration studies.

```
install.sh      downloads and builds everything into ./build
run/            benchmark input, Si cell, and the Slurm script
models/         every potential
```

## Machine

TACC Stampede3, one Sapphire Rapids node (`spr` queue):

| | |
|---|---|
| CPU | 2 × Intel Xeon CPU Max 9480, 56 cores each (112 cores, 1 thread per core), 1.9 GHz base, 3.5 GHz max |
| Memory | 128 GB HBM2e on the CPU package, no DDR (2 NUMA nodes) |
| OS | Rocky Linux 9.8, kernel 5.14 |
| Compilers | Intel oneAPI 2024.0 (icx/icpx/ifort), Intel MPI 2021.11, MKL 2024.0 |

## 1. Install

```bash
./install.sh
```

Takes about 25 minutes. It downloads every code at the exact version used for the timings and builds:

| Program | Runs |
|---|---|
| `build/build-compare/lmp_compare` | SW, Tersoff, GAP-18, MTP, ACE, ChIMES (LAMMPS stable_30Sep2026_update1) |
| `build/lammps-mace/build-cpu/lmp_mace_cpu` | MACE-MP-0 (ACEsuit LAMMPS fork with libtorch 2.5.0 CPU) |
| `build/chimes/build/libchimescalc.so` | ChIMES library, used only to build the ChIMES tables |

It also unpacks the GAP-18 model, which is stored compressed.

## 2. Run

```bash
cd run
sbatch -A <allocation> run_benchmark.slurm
```

Takes about 11 minutes, plus about 6 minutes the first time to build the ChIMES SVD-4|2 tables
(`models/ChIMES-PW91/make_tables.sh`, about 4.6 GB). Results go to `run/speeds.txt` (one line per potential) and `run/logs/` (full LAMMPS output).

What each run does (`run/in.bench`):

- The 216-atom diamond Si cell (`run/data.lammps`) is repeated 5 × 5 × 5, giving 27,000 atoms.
- Atoms start at 600 K and run NVE with a 1 fs timestep.
- Three warm-up steps, then a timed run of 10 s. The paper used 45 s; change `TIME` in `run_benchmark.slurm`.
- Every potential uses 112 MPI ranks, one per core.
- MACE-MP-0 is the exception: 1 MPI rank with 112 OpenMP threads, on a 2 × 2 × 2 cell (1,728 atoms), its fastest
  setup on this node.

Speed is reported in thousands of atom-steps per second for the whole node.

## Models

| Potential | Folder | Trained on |
|---|---|---|
| ChIMES, O4 = 2–6 | `ChIMES-PW91/O4_<n>/params.txt` (fitted model), `trad/` (direct evaluation), `svd4x2/` (SVD-4\|2 tables, built on the first run) | PW91 |
| SW | `SW/Si.sw` | empirical |
| Tersoff | `Tersoff/Si.tersoff` (Tersoff 1988, Si(B)) | empirical |
| GAP-18 | `GAP-18/` | PW91 |
| MTP | `MTP/direct_16.mtp` | PW91 |
| ACE | `ACE/Si_npj_CompMat2021.ace` | PW91 |
| MACE-MP-0, medium | `MACE-MP-0/mace-mp-0-medium.float32.model-lammps.pt` (single precision) | PBE (MPtrj) |

## Reference speeds

`run/speeds.txt` from a fresh install and run on one `spr` node (December 2026, 10 s timed runs), in thousands
of atom-steps per second:

| Potential | Speed |
|---|---|
| SW | 89,411 |
| Tersoff | 64,917 |
| MTP | 1,024 |
| ACE | 19.8 |
| GAP-18 | 7.0 |
| MACE-MP-0 | 1.4 |
| ChIMES SVD-4\|2, O4 = 2 / 3 / 4 / 5 / 6 | 329 / 289 / 254 / 216 / 179 |
| ChIMES direct, O4 = 2 / 3 / 4 / 5 / 6 | 17.7 / 15.5 / 9.4 / 3.8 / 0.9 |
