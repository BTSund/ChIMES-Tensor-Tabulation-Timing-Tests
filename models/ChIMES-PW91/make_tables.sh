#!/bin/bash
# Builds the SVD-4|2 tables of every ChIMES model (O4 = 2-6) into O4_<n>/svd4x2/ (about 6 minutes on one SPR node).
# run_benchmark.slurm calls this the first time it runs.
#
# For each model it:
#   1. tabulates the 2- and 3-body terms of params.txt with the ChIMES tabulator,
#   2. marks those terms as tabulated in svd4x2/params.txt (make_tabulated.py),
#   3. factors the 4-body coefficients with an SVD and tabulates the factors (SVD-4x2.py),
#   4. points svd4x2/params.txt at the 4-body tables.
#
# Needs: python3 with numpy, and the ChIMES library built by install.sh.

set -e
HERE=$(cd "$(dirname "$0")" && pwd)
CHIMES=$HERE/../../build/chimes      # ChIMES source and library, from install.sh

for n in 2 3 4 5 6; do
  echo "Building tables for O4 = $n"
  mkdir -p $HERE/O4_$n/svd4x2
  cd $HERE/O4_$n/svd4x2

  # 1. 2- and 3-body tables (grid spacing 0.001 A for pairs, 0.05 A for triplets)
  cat > config.py <<EOF
CHMS_REPO  = "$CHIMES/"
PARAM_FILE = "../params.txt"
PAIRTYPES  = [0]
PAIRSTART  = [1.55]
PAIRSTOP   = [7.0]
PAIRSTEP   = [0.001]
TRIPTYPES  = [0]
TRIPSTART  = [1.55]
TRIPSTOP   = [6]
TRIPSTEP   = [0.05]
EOF
  python3 $CHIMES/util/tabulator/tabulator.py > tabulator.log
  test -s chimes_scan_3b.type_0.dat.force      # stop here if the tabulator failed
  rm -f chimes_scan_2b.type_0.dat chimes_scan_3b.type_0.dat chimes_scan_2+3b.type_0.dat

  # 2. Copy the model, with its 2- and 3-body terms read from the tables
  python3 $HERE/make_tabulated.py ../params.txt params.txt

  # 3. 4-body SVD-4|2 tables (grid spacing 0.15 A, singular values kept down to 1e-8 relative)
  cat > config.py <<EOF
PARAM_FILE      = "../params.txt"
NPROCS          = 112
QUAD_CHUNK_SIZE = 2000
QUADTYPES       = [0]
QUADSTART       = [1.55]
QUADSTOP        = [5.0]
QUADSTEP        = [0.15]
SVD_TRUNC_TOL   = 1.0e-8
EOF
  python3 $HERE/SVD-4x2.py > svd.log

  # 4. Tell ChIMES to use the 4-body tables
  sed -i '/^PAIRMAPS: 1$/i\
4B SVD4X2 TABLES: 1\
0 chimes_scan_4b_svd4x2.type_0.left.dat chimes_scan_4b_svd4x2.type_0.right.dat chimes_scan_4b_svd4x2.type_0.meta\
' params.txt

  rm -rf config.py __pycache__
done
