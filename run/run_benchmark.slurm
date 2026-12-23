#!/bin/bash
#SBATCH -J si_benchmark
#SBATCH -p spr
#SBATCH -N 1
#SBATCH -n 112
#SBATCH -t 00:45:00
#SBATCH -o benchmark.%j.out
#
# Times every Si potential on one Stampede3 SPR node (2 x Intel Xeon CPU Max 9480, 112 cores).
#
# Submit from this folder:   sbatch -A <allocation> run_benchmark.slurm
#
# Results:  speeds.txt         one line per potential
#           logs/<model>.log   full LAMMPS output

module load intel/24.0 impi/21.11
set -f      # stop the shell from expanding the "* *" in pair_coeff

RUN=$(pwd)
MODELS=$RUN/../models
LMP=$RUN/../build/build-compare/lmp_compare
LMP_MACE=$RUN/../build/lammps-mace/build-cpu/lmp_mace_cpu
export LD_LIBRARY_PATH=$RUN/../build/libtorch/lib:$LD_LIBRARY_PATH

TIME=10     # seconds of timed MD per potential (the paper used 45)

# The first time only: build the ChIMES SVD-4|2 tables (about 6 minutes)
if [ ! -f $MODELS/ChIMES-PW91/O4_6/svd4x2/params.txt ]; then
  bash $MODELS/ChIMES-PW91/make_tables.sh
fi

mkdir -p logs
printf "%-20s %8s %8s %10s %24s\n" "Model" "Atoms" "Steps" "Time (s)" "Speed (katom-steps/s)" > speeds.txt


# Add one line to speeds.txt, from the last "Loop time" and "Performance" lines of the log (the timed run)
summarize() {
  awk -v name=$1 '
    /^Loop time/   { t = $4; for (i = 1; i <= NF; i++) { if ($i == "steps") steps = $(i-1); if ($i == "atoms") atoms = $(i-1) } }
    /^Performance/ { speed = $(NF-1); unit = $NF }
    END {
      if (unit ~ /^M/)    speed *= 1000
      if (unit ~ /^atom/) speed /= 1000
      printf "%-20s %8d %8d %10.1f %24.1f\n", name, atoms, steps, t, speed
    }' logs/$1.log >> speeds.txt
}

# Run one potential on 112 MPI ranks (one per core), from the folder that holds its files
#   usage: run NAME FOLDER UNITS PAIR_STYLE PAIR_COEFF
run() {
  cd $MODELS/$2
  OMP_NUM_THREADS=1 ibrun $LMP -in $RUN/in.bench -log $RUN/logs/$1.log -screen none \
    -var data $RUN/data.lammps -var rep 5 -var time $TIME \
    -var units $3 -var style "$4" -var coeff "$5"
  cd $RUN
  summarize $1
}


run SW        SW        metal  sw              "* * Si.sw Si"
run Tersoff   Tersoff   metal  tersoff         "* * Si.tersoff Si"
run MTP       MTP       metal  "mlip mlip.ini" "* *"
run ACE       ACE       metal  pace            "* * Si_npj_CompMat2021.ace Si"
run GAP-18    GAP-18    metal  quip            "* * gp_iter6_sparse9k.xml \"Potential xml_label=GAP_2017_6_17_60_4_3_56_165\" 14"

for n in 2 3 4 5 6; do
  run ChIMES-O4_$n-SVD4x2  ChIMES-PW91/O4_$n/svd4x2  real  chimesFF  "* * ./params.txt"
  run ChIMES-O4_$n-Trad    ChIMES-PW91/O4_$n/trad    real  chimesFF  "* * ./params.txt"
done


# MACE-MP-0 is fastest as 1 MPI rank with 112 OpenMP threads, on a smaller 2 x 2 x 2 cell (1,728 atoms)
cd $MODELS/MACE-MP-0
OMP_NUM_THREADS=112 MKL_NUM_THREADS=112 mpirun -np 1 $LMP_MACE -in $RUN/in.bench -log $RUN/logs/MACE-MP-0.log -screen none \
  -var data $RUN/data.lammps -var rep 2 -var time $TIME \
  -var units metal -var style "mace no_domain_decomposition" -var coeff "* * mace-mp-0-medium.float32.model-lammps.pt Si"
cd $RUN
summarize MACE-MP-0


cat speeds.txt
