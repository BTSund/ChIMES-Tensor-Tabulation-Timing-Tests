#!/bin/bash
# Builds the two LAMMPS programs used by the benchmark, in ./build (about 25 minutes):
#
#   build/build-compare/lmp_compare           runs SW, Tersoff, GAP-18, MTP, ACE and ChIMES
#   build/lammps-mace/build-cpu/lmp_mace_cpu  runs MACE-MP-0
#
# It also builds the ChIMES library (used to build the ChIMES tables) and unpacks the GAP-18 model.
#
# Usage:  ./install.sh
#
# Written for TACC Stampede3 (Intel oneAPI 2024.0 compilers, Intel MPI and MKL).
# On another machine, change the module line below.

set -e
module load intel/24.0 impi/21.11 cmake/4.1.1

cd "$(dirname "$0")"
mkdir build
cd build
BUILD=$(pwd)


# 1. Download the source code, at the exact versions used for the timings
git clone -q --depth 1 -b stable_30Sep2026_update1 https://github.com/lammps/lammps.git lammps

git clone -q https://github.com/BTSund/chimes_calculator-TSFork.git chimes
git -C chimes checkout -q ac9d8f4a907970a84bf4248efb1095190304771c

git clone -q https://gitlab.com/ashapeev/mlip-2.git mlip-2
git -C mlip-2 checkout -q fc3b0721b4d0eb1befcc4eb48269dfc6812f37d4

git clone -q https://gitlab.com/ashapeev/interface-lammps-mlip-2.git mlip-iface
git -C mlip-iface checkout -q a59780dccf8e7481218524ba3fc366966dc2f35b

git clone -q https://github.com/ACEsuit/lammps.git lammps-mace
git -C lammps-mace checkout -q 4d222cb3ee2a6b14083c778968497bf9e0efc4b4

curl -sSL -o libtorch.zip https://download.pytorch.org/libtorch/cpu/libtorch-cxx11-abi-shared-with-deps-2.5.0%2Bcpu.zip
unzip -q libtorch.zip
rm libtorch.zip


# 2. Build the MTP library (mlip-2).
#    Its configure script picks the retired icpc compiler, so the compiler settings are written here instead.
cd $BUILD/mlip-2
./configure --compiler=intel --blas=mkl
cat > make/config.mk <<EOF
PREFIX = .
BIN_DIR = \$(PREFIX)/bin
LIB_DIR = \$(PREFIX)/lib
CC_EXE  = mpiicx
CXX_EXE = mpiicpx
FC_EXE  = mpiifort
CC_LIB  = icx
CXX_LIB = icpx
FC_LIB  = ifort
CPPFLAGS += -O3 -I$MKLROOT/include
FFLAGS   += -O3
CXXFLAGS += -DMLIP_MPI -DMLIP_INTEL_MKL
LDFLAGS  += -L$MKLROOT/lib/intel64 -lmkl_rt -lifcore
EOF
make -j 8 libinterface


# 3. Add the ChIMES and MTP pair styles to LAMMPS
cd $BUILD
cp chimes/chimesFF/src/chimesFF.h      chimes/chimesFF/src/chimesFF.cpp    lammps/src/MANYBODY/
cp chimes/etc/lmp/src/pair_chimes.h    chimes/etc/lmp/src/pair_chimes.cpp  lammps/src/MANYBODY/
cp mlip-iface/LAMMPS/USER-MLIP/pair_MLIP.h  mlip-iface/LAMMPS/USER-MLIP/pair_MLIP.cpp  lammps/src/MANYBODY/

# ChIMES also needs one extra function, Pair::ev_tally_mb, in LAMMPS' pair.h and pair.cpp
sed -i '/void ev_tally_full(int, double/a\  void ev_tally_mb(int ninteractionatoms, int npairs, int atmpairidxlst[6][2], double evdwl, std::vector<double> stress);' lammps/src/pair.h
sed -n '/^void Pair::ev_tally_mb(/,/^}/p' chimes/etc/lmp/etc/pair.cpp >> lammps/src/pair.cpp


# 4. Build lmp_compare (MPI only, no OpenMP)
#    -DTABULATION -DCHIMES_4B_TAB_3D turn on ChIMES' tabulated (SVD-4|2) evaluation.
mkdir $BUILD/build-compare
cd $BUILD/build-compare
cmake ../lammps/cmake \
  -D CMAKE_BUILD_TYPE=Release \
  -D CMAKE_C_COMPILER=icx  -D CMAKE_CXX_COMPILER=icpx  -D CMAKE_Fortran_COMPILER=ifort \
  -D MPI_C_COMPILER=mpiicx -D MPI_CXX_COMPILER=mpiicpx \
  -D CMAKE_CXX_FLAGS="-DTABULATION -DCHIMES_4B_TAB_3D" \
  -D CMAKE_Fortran_FLAGS="-diag-disable=10448" \
  -D BUILD_MPI=yes -D BUILD_OMP=no \
  -D PKG_MANYBODY=yes -D PKG_ML-PACE=yes -D PKG_ML-QUIP=yes -D DOWNLOAD_QUIP=yes \
  -D BLA_VENDOR=Intel10_64lp_seq \
  -D CMAKE_CXX_STANDARD_LIBRARIES="$BUILD/mlip-2/lib/lib_mlip_interface.a -lmkl_intel_lp64 -lmkl_sequential -lmkl_core" \
  -D LAMMPS_MACHINE=compare
make -j 8


# 5. Build lmp_mace_cpu (MPI + OpenMP, linked to libtorch)
mkdir $BUILD/lammps-mace/build-cpu
cd $BUILD/lammps-mace/build-cpu
cmake ../cmake \
  -D CMAKE_BUILD_TYPE=Release \
  -D CMAKE_C_COMPILER=icx  -D CMAKE_CXX_COMPILER=icpx \
  -D MPI_C_COMPILER=mpiicx -D MPI_CXX_COMPILER=mpiicpx \
  -D CMAKE_CXX_STANDARD=17 -D CMAKE_CXX_STANDARD_REQUIRED=ON \
  -D BUILD_MPI=yes -D BUILD_OMP=yes \
  -D PKG_OPENMP=yes -D PKG_ML-MACE=yes \
  -D CMAKE_PREFIX_PATH=$BUILD/libtorch \
  -D CMAKE_POLICY_VERSION_MINIMUM=3.5 \
  -D LAMMPS_MACHINE=mace_cpu
make -j 8


# 6. Build the ChIMES library, which models/ChIMES-PW91/make_tables.sh uses to build the ChIMES tables
mkdir $BUILD/chimes/build
cd $BUILD/chimes/build
cmake .. -D CMAKE_BUILD_TYPE=Release
make -j 8


# 7. Unpack the GAP-18 sparse points (stored compressed because the file is 176 MB)
cd $BUILD/../models/GAP-18
bunzip2 -k gp_iter6_sparse9k.xml.sparseX.GAP_2017_6_17_60_4_3_56_1651.bz2


echo
echo "Done. Built:"
ls -l $BUILD/build-compare/lmp_compare $BUILD/lammps-mace/build-cpu/lmp_mace_cpu $BUILD/chimes/build/libchimescalc.so
