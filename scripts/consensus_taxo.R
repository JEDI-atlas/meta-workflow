# Make consensus taxonomy from dada2 assignation with pr2 and silva reference databases ----

############################################################################################
############################################################################################
# This script is part of the jedi meta-workflow, it generates and exports taxonomic tables.
# Usage: Rscript scripts/consensus_taxo.R <export_option>
#
# Input:
# Reads in the output of ampliseq/dada2
#
# Outputs:
# Its outputs are given for each study, regrouping its eventual groups, in output/<STUDY>.
# If the consensus taxonomy is exported, the aggregated consensus taxonomy (taxonomy.tsv) will be as well. 
# It is the aggregation of all the consensus taxonomies of all the studies.  
#
# Consensus
# taxonomy.tsv:
# dada2 assignated taxonomy: with pr2, silva and a consensus (either pr2 and silva depending on the ASV)
# The consensus confidence refers to the most precise taxonomic level kept
# rows: ASVs
# columns: pr2, silva and consensus taxonomies and confidences, consensus database
#
# Domain conflicts
# domain_conflicts.tsv
# the conflicts on the domain level: ASVs for which pr2 and silva led to different assignation with dada2
# rows: ASVs
# columns: pr2 domain, silva domain (and the associated full taxonomy)
#
#
# The export option (-e) allows to chose which tables will be exported
# The arguments are either "consensus" (consensus table), "conflicts" (domain conflicts table) or "both" (both tables).
# Default is "none" (the script doesn't run).
############################################################################################
############################################################################################

#Generate the tables only if relevant export option

# Export option ----
args <- commandArgs(trailingOnly = TRUE)
add_studies <- args[1]
conflicts <- args[2] #to export domain conflicts tables or not


# Libraries and functions ----  
library(tidyverse)
library(stringmagic)
library(stringr)

source("scripts/functions_taxo.R")
  

## Read files ----

#add_studies="tmp/one_study.txt"

taxo_files_pr2 <- list.files(path="output/ampliseq", pattern="^ASV_tax.pr2", recursive=TRUE, full.names=TRUE)
taxo_files_silva <- list.files(path="output/ampliseq", pattern="^ASV_tax.silva", recursive=TRUE, full.names=TRUE)


if (add_studies != "tmp/studies_list.txt"){
  studies_match <- str_c(readLines(add_studies), collapse = "|")
  taxo_files_pr2 <- str_subset(taxo_files_pr2, studies_match)
  taxo_files_silva <- str_subset(taxo_files_silva, studies_match)
}

studies_names <- str_remove_all(taxo_files_pr2, "^output/ampliseq/|/dada2.+") |> 
  str_replace("/Group_", "_G")

pr2_taxonomic_tables <- taxo_files_pr2 |>  
  set_names(str_c("pr2_", studies_names)) |> 
  map(read_tsv, show_col_types = FALSE)
  
silva_taxonomic_tables <- taxo_files_silva |>  
  set_names(str_c("silva_", studies_names)) |> 
  map(read_tsv, show_col_types = FALSE)
  


## Make consensus taxonomy ----

# Formatted tables for each projects for silva and pr2
pr2_taxonomic_tables <- map(pr2_taxonomic_tables, format_taxo_table_pr2)
silva_taxonomic_tables <- map(silva_taxonomic_tables, format_taxo_table_silva)
  

# Table with both pr2 and silva complete taxonomies
pr2_silva_consensus <-  map2(.x= pr2_taxonomic_tables, 
                             .y= silva_taxonomic_tables,
                             .f= ~ full_join(.x, .y, by="ASV_ID")) |>
                        set_names(studies_names)
  
# Add the consensus taxonomy on the joined taxonomic tables
pr2_silva_consensus <- map(pr2_silva_consensus, .f=make_consensus_taxo)

#############################################
# Make the table aggregated with all the studies before merging the groups together to keep the info

# Transform the list of tables in one big table (with repetition)
binded_tables <- bind_rows(pr2_silva_consensus, .id="Studies") |> 
  select(ASV_ID, Studies, consensus_dada2_taxonomy, consensus_dada2_confidence, consensus_db) |>
  group_by(ASV_ID) |> 
  mutate(Studies = str_c(Studies, collapse="-")) |> 
  ungroup()

#############################################

# Aggregate the groups of the studies to have one file per study
# Extract the studies names with their group multiplicity and row-bind the groups
prefixes <- sub("_G\\d+$", "", names(pr2_silva_consensus))
pr2_silva_consensus <- split(pr2_silva_consensus, prefixes) |> 
  map(bind_rows)

# Make a consensus between thge taxonomies of the ASVs repeated present in more then one group for the same study
pr2_silva_consensus <- map(pr2_silva_consensus, manage_repeated_ASV) |> 
  map(~ select(.x, ASV_ID,	pr2_dada2_taxonomy,	pr2_dada2_confidence,	pr2_dada2_allConfidences,
                silva_dada2_taxonomy, silva_dada2_confidence,	silva_dada2_allConfidences,
                consensus_dada2_taxonomy,	consensus_dada2_confidence,	consensus_db))


#Export the tables to output/final_files/per_study

## Export the consensus taxonomy per study
walk2(.x=pr2_silva_consensus,
      .y=prefixes,
      .f= ~ write_tsv(.x,
                      file=str_c("output/final_files/per_study/", .y, "/",
                                 "taxonomy.tsv"), append=FALSE)
      )

if (conflicts=="yes"){  
  ## Export the domain conflicts
  domain_conflicts_per_study <- map(pr2_silva_consensus, domain_conflict)
  
  walk2(.x=domain_conflicts_per_study,
        .y=prefixes,
        .f= ~ write_tsv(.x,
                        file=str_c("output/final_files/per_study/", .y, "/",
                                   "domain_conflicts.tsv"), append=FALSE)
  )
}



##### Aggregate taxonomy - one table for all the studies ----
############################################################################################
# The following code part generates and exports one aggregated consensus taxonomy table.
# It only runs if "consensus" or "both" were chosen as export option for main.sh
#
# Input:
# pr2_silva_consensus list of tables from consensus_taxo.R script
#
# Output:
# One aggregated consensus taxonomic table
#
#Columns of the final table:
#ASV_ID: all the ASV IDs, written only once
#Studies: column listing all the studies where the ASV is found
#consensus_taxo: consensus of all consensus_dada2_taxonomy for the ASV (shortest)
#consensus_conf: consensus of all consensus_dada2_confidence for the ASV (smallest)
#consensus_db: reference database used for the consensus_dada2_taxonomy kept (silva or pr2)
#
############################################################################################

# When an ASV has different taxonomies in different studies, we keep the shortest one.
# We expect small differences bc they are due to non exact reproducibility in dada2

# binded_tables was made before regrouping  

# Taxonomy table with the consensus taxonomy for all the projects
aggregated_consensus_taxonomy <- manage_repeated_ASV(binded_tables) |> 
  select(ASV_ID, Studies, consensus_dada2_taxonomy, 
          consensus_dada2_confidence, consensus_db)
  
  
## Export aggregated consensus taxonomy table ----
write_tsv(aggregated_consensus_taxonomy,
          file="output/final_files/aggregated/taxonomy.tsv",
          append=FALSE)
