{
  lib,
  stdenv,
  fetchFromGitHub,
  perl,
  python3,
  gfortran,
  gzip,
  coreutils,
  gnugrep,
  makeWrapper,
}:

let
  pythonWrapped = python3.withPackages (ps: [ ps.numpy ]);
in
stdenv.mkDerivation (finalAttrs: {
  pname = "dalilite";
  version = "5.1.0";

  src = fetchFromGitHub {
    owner = "liisaholm";
    repo = "DaliLite.v5";
    rev = "v.${finalAttrs.version}";
    hash = "sha256-6OCPcgGtHPc7mGUQJniPKh/3FrAxBR/WMji7Y1vOzVs=";
  };

  strictDeps = true;

  nativeBuildInputs = [
    gfortran
    makeWrapper
  ];

  postPatch = ''
    substituteInPlace src/dsspcmbi/DsspCMBI.c \
      --replace-fail 'fprintf(tapeout, gDSSP_Version);' 'fprintf(tapeout, "%s", gDSSP_Version);'
  '';

  makeFlags = [
    "-C"
    "bin"
    "CC=${stdenv.cc.targetPrefix}gcc"
    "FC=${gfortran}/bin/gfortran"
    "CFLAGS=-O3"
  ];

  installPhase = ''
    runHook preInstall

    install -d $out/share/dalilite/bin

    # Perl/Python scripts and modules.
    cp bin/*.pl bin/*.pm bin/*.py bin/puu.default $out/share/dalilite/bin/

    # Serial compiled executables (no MPI).
    cp bin/serialcompare bin/pipe bin/filter95fitz bin/selfdccp \
      bin/pipedccp bin/fssp bin/puu bin/puutos bin/dsspcmbi \
      $out/share/dalilite/bin/

    install -d $out/bin
    cat > $out/bin/dalilite-pairwise <<'ENDOFSCRIPT'
    #!/bin/bash
    set -euo pipefail

    if [ $# -ne 3 ]; then
      echo "Usage: dalilite-pairwise QUERY_PDB TARGET_PDB OUTPUT_DIR" >&2
      exit 1
    fi

    QUERY_PDB="$(realpath "$1")"
    TARGET_PDB="$(realpath "$2")"
    mkdir -p "$3"
    OUTPUT_DIR="$(realpath "$3")"

    WORKDIR="$(mktemp -d)"
    trap 'rm -rf "$WORKDIR"' EXIT

    # Copy inputs under short names, preserving compressed-file suffixes.
    case "$QUERY_PDB" in
      *.gz) QNAME=query.pdb.gz ;;
      *) QNAME=query.pdb ;;
    esac
    case "$TARGET_PDB" in
      *.gz) TNAME=target.pdb.gz ;;
      *) TNAME=target.pdb ;;
    esac
    cp "$QUERY_PDB" "$WORKDIR/$QNAME"
    cp "$TARGET_PDB" "$WORKDIR/$TNAME"
    mkdir "$WORKDIR/DAT"

    cd "$WORKDIR"

    perl @dalilite@/bin/dali.pl \
      --pdbfile1 "$QNAME" \
      --pdbid1 mol1 \
      --pdbfile2 "$TNAME" \
      --pdbid2 mol2 \
      --dat1 DAT/ \
      --dat2 DAT/ \
      --outfmt "summary,alignments,equivalences,transrot" \
      --clean

    # Collect generated outputs into the requested output directory.
    produced=false
    for result in mol1*.txt; do
      if [ -f "$result" ]; then
        produced=true
        break
      fi
    done
    if ! $produced; then
      echo "ERROR: No mol1*.txt output produced" >&2
      exit 1
    fi

    for result in mol1*.txt mol1*.tsv mol1*.html; do
      if [ -f "$result" ]; then
        cp "$result" "$OUTPUT_DIR/"
      fi
    done
    ENDOFSCRIPT
    chmod +x $out/bin/dalilite-pairwise

    substituteInPlace $out/bin/dalilite-pairwise \
      --replace-fail '@dalilite@' "$out/share/dalilite" \
      --replace-fail '#!/bin/bash' '#!${stdenv.shell}'

    wrapProgram $out/bin/dalilite-pairwise \
      --prefix PATH : ${
        lib.makeBinPath [
          perl
          pythonWrapped
          gzip
          coreutils
          gnugrep
        ]
      }

    install -Dm644 LICENCE $out/share/licenses/${finalAttrs.pname}/LICENCE

    runHook postInstall
  '';

  meta = {
    description = "Standalone program for pairwise protein structural alignment";
    homepage = "https://github.com/liisaholm/DaliLite.v5";
    license = lib.licenses.unfreeRedistributable;
    maintainers = with lib.maintainers; [ ggpeti ];
    mainProgram = "dalilite-pairwise";
    platforms = lib.platforms.linux;
  };
})
