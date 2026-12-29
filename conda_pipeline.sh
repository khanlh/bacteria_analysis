#!/bin/bash

# ==========================================================
# PIPELINE WGS LONG-READ (ONT) → Assembly → Annotation
# Tools: NanoFilt → Flye → Medaka → Quast → Prokka → GTDB-Tk → Abricate → Bakta
#
# Usage:
#   GTDBTK_DB=... BAKTA_DB=... BAKTA_VFDB=... \
#     bash conda_pipeline.sh <input_reads.fastq.gz> <output_root_dir>
#
# Environment variables:
#   GTDBTK_DB   GTDB-Tk reference data directory (required)
#   BAKTA_DB    Bakta database directory (required)
#   BAKTA_VFDB  Protein FASTA passed to bakta --proteins (required)
#   ENVS_DIR    Folder holding nanofilt-env, medaka-env, quast-env, prokka-env,
#               abricate-env and bakta-env (optional; without it, all tools
#               must be on PATH)
#   FLYE        Flye executable (default: flye)
# ==========================================================

# -------------------------
# Input
# -------------------------
INPUT_READS="$1"
OUTPUT_ROOT="$2"

if [ -z "$INPUT_READS" ] || [ -z "$OUTPUT_ROOT" ]; then
  echo "Usage: bash conda_pipeline.sh <reads.fastq.gz> <output_root_dir>"
  exit 1
fi

: "${GTDBTK_DB:?Set GTDBTK_DB to the GTDB-Tk reference data directory}"
: "${BAKTA_DB:?Set BAKTA_DB to the Bakta database directory}"
: "${BAKTA_VFDB:?Set BAKTA_VFDB to the protein FASTA for Bakta}"
FLYE="${FLYE:-flye}"

# Activate one of the environments in ENVS_DIR, if it is set
activate_env() {
  if [ -n "$ENVS_DIR" ]; then
    source "$ENVS_DIR/$1/bin/activate"
  fi
}

echo "Input reads: $INPUT_READS"
echo "Output root: $OUTPUT_ROOT"
mkdir -p "$OUTPUT_ROOT"

# -------------------------
# 1. NanoFilt - Filter long reads
# -------------------------
activate_env nanofilt-env
mkdir -p "$OUTPUT_ROOT/nanofilt"

zcat "$INPUT_READS" | NanoFilt -q 10 -l 1000 > "$OUTPUT_ROOT/nanofilt/filtered.fastq"

echo "NanoFilt completed"

# -------------------------
# 2. Flye - Genome assembly
# -------------------------
mkdir -p "$OUTPUT_ROOT/flye"

"$FLYE" \
  --nano-raw "$OUTPUT_ROOT/nanofilt/filtered.fastq" \
  --out-dir "$OUTPUT_ROOT/flye" \
  --threads 100

ASSEMBLY="$OUTPUT_ROOT/flye/assembly.fasta"

echo "Flye assembly completed"

# -------------------------
# 3. Medaka - Polishing
# -------------------------
mkdir -p "$OUTPUT_ROOT/medaka"

activate_env medaka-env
medaka_consensus \
  -i "$OUTPUT_ROOT/nanofilt/filtered.fastq" \
  -d "$ASSEMBLY" \
  -o "$OUTPUT_ROOT/medaka" \
  -t 100

POLISHED="$OUTPUT_ROOT/medaka/consensus.fasta"

echo "Medaka polishing completed"

# -------------------------
# 4. Quast - Assembly quality assessment
# -------------------------
mkdir -p "$OUTPUT_ROOT/quast"

activate_env quast-env
quast "$POLISHED" -o "$OUTPUT_ROOT/quast"

echo "QUAST completed"

# -------------------------
# 5. Prokka - Genome annotation
# -------------------------
mkdir -p "$OUTPUT_ROOT/prokka"

activate_env prokka-env
prokka \
  --outdir "$OUTPUT_ROOT/prokka" \
  --prefix genome \
  --kingdom Bacteria \
  --cpus 100 \
  "$POLISHED" \
  --force

echo "Prokka annotation completed"

# -------------------------
# 6. GTDB-Tk - Taxonomy classification
# -------------------------
mkdir -p "$OUTPUT_ROOT/gtdbtk"

export GTDBTK_DATA_PATH="$GTDBTK_DB"

gtdbtk classify_wf \
  --genome_dir "$OUTPUT_ROOT/medaka" \
  --extension fasta \
  --out_dir "$OUTPUT_ROOT/gtdbtk" \
  --cpus 100 \
  --skip_ani_screen

echo "GTDB-Tk classification completed"

# -------------------------
# 7. Abricate - AMR / virulence genes
# -------------------------
mkdir -p "$OUTPUT_ROOT/abricate"

activate_env abricate-env
# Optional filters: --mincov 50 --minid 55
abricate \
  --db custom_card \
  "$POLISHED" \
  > "$OUTPUT_ROOT/abricate/abricate_card.tsv"

echo "Abricate completed"

# -------------------------
# 8. Bakta - Genome annotation
# -------------------------
mkdir -p "$OUTPUT_ROOT/bakta"

activate_env bakta-env
bakta \
  --db "$BAKTA_DB" \
  --proteins "$BAKTA_VFDB" \
  --output "$OUTPUT_ROOT/bakta" \
  --threads 8 \
  --skip-trna \
  --force \
  "$POLISHED"

echo "Bakta annotation completed"

echo "Pipeline finished successfully"

