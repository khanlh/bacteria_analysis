nextflow.enable.dsl=2

/*
 * ONT bacterial assembly, annotation and taxonomy.
 * NanoFilt → Filtlong → Flye → Medaka → QUAST, Prokka, Kraken2 or GTDB-Tk, Abricate, Bakta
 * One sample per run. Default parameters are in nextflow.config.
 */

workflow {

    if ( !(params.tax_method in ['kraken2', 'gtdbtk']) ) {
        error "--tax_method must be 'kraken2' or 'gtdbtk'"
    }
    def tax_db = params.tax_method == 'kraken2' ? 'kraken2_db' : 'gtdbtk_db'
    ['reads', 'bakta_db', 'bakta_vfdb', tax_db].each { name ->
        if ( !params[name] ) error "Missing --${name}"
    }

    reads_ch = Channel.fromPath(params.reads, checkIfExists: true)

    NANOFILT(reads_ch)
    FILTLONG(NANOFILT.out)
    FLYE(FILTLONG.out)
    MEDAKA(FILTLONG.out, FLYE.out)

    QUAST(MEDAKA.out)
    PROKKA(MEDAKA.out)
    ABRICATE(MEDAKA.out)
    BAKTA(MEDAKA.out, file(params.bakta_db, checkIfExists: true), file(params.bakta_vfdb, checkIfExists: true))

    if ( params.tax_method == 'kraken2' ) {
        KRAKEN2(MEDAKA.out, file(params.kraken2_db, checkIfExists: true))
    } else {
        GTDBTK(MEDAKA.out, file(params.gtdbtk_db, checkIfExists: true))
    }
}

/*********************************
 * Processes
 * Databases are path inputs, so Nextflow mounts them in the containers.
 *********************************/

process NANOFILT {
    publishDir "${params.outdir}/nanofilt", mode: 'copy'
    input:
      path reads
    output:
      path "nanofilt.fastq"
    script:
    def cat = reads.name.endsWith('.gz') ? 'gzip -dc' : 'cat'
    "${cat} ${reads} | NanoFilt -q 10 -l 1000 > nanofilt.fastq"
}

process FILTLONG {
    publishDir "${params.outdir}/filtlong", mode: 'copy'
    input:
      path reads
    output:
      path "filtlong.fastq"
    script:
    "filtlong --min_length ${params.min_length} --keep_percent ${params.keep_percent} ${reads} > filtlong.fastq"
}

process FLYE {
    publishDir "${params.outdir}/flye", mode: 'copy'
    input:
      path reads
    output:
      path "assembly.fasta"
    script:
    "flye --nano-raw ${reads} --out-dir flye_out --threads ${task.cpus} && cp flye_out/assembly.fasta assembly.fasta"
}

process MEDAKA {
    publishDir "${params.outdir}/medaka", mode: 'copy'
    input:
      path reads
      path asm
    output:
      path "consensus.fasta"
    script:
    "medaka_consensus -i ${reads} -d ${asm} -o medaka_out -t ${task.cpus} && cp medaka_out/consensus.fasta consensus.fasta"
}

process QUAST {
    publishDir "${params.outdir}/quast", mode: 'copy'
    input:
      path fasta
    output:
      path "quast_out"
    script:
    "quast ${fasta} -o quast_out --threads ${task.cpus}"
}

process PROKKA {
    publishDir "${params.outdir}/prokka", mode: 'copy'
    input:
      path fasta
    output:
      path "prokka_out"
    script:
    "prokka --outdir prokka_out --prefix genome --kingdom Bacteria --cpus ${task.cpus} --force ${fasta}"
}

process KRAKEN2 {
    publishDir "${params.outdir}/kraken2", mode: 'copy'
    input:
      path fasta
      path db
    output:
      path "kraken2_out"
    script:
    "mkdir kraken2_out && kraken2 --db ${db} --threads ${task.cpus} --use-names --report kraken2_out/kraken2.report --output kraken2_out/kraken2.out ${fasta}"
}

process GTDBTK {
    publishDir "${params.outdir}/gtdbtk", mode: 'copy'
    input:
      path fasta
      path db
    output:
      path "gtdbtk_out"
    script:
    "export GTDBTK_DATA_PATH=\$PWD/${db} && mkdir genomes && cp ${fasta} genomes/consensus.fasta && gtdbtk classify_wf --genome_dir genomes --extension fasta --out_dir gtdbtk_out --cpus ${task.cpus} --skip_ani_screen"
}

process ABRICATE {
    publishDir "${params.outdir}/abricate", mode: 'copy'
    input:
      path fasta
    output:
      path "abricate_${params.abricate_db}.tsv"
    script:
    "abricate --db ${params.abricate_db} ${fasta} > abricate_${params.abricate_db}.tsv"
}

process BAKTA {
    publishDir "${params.outdir}/bakta", mode: 'copy'
    input:
      path fasta
      path db
      path proteins
    output:
      path "bakta_out"
    script:
    "bakta --db ${db} --proteins ${proteins} --output bakta_out --threads ${task.cpus} --skip-trna --force ${fasta}"
}
