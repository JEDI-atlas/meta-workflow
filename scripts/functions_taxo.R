## Functions for the taxonomic tables
# Used in consensus_taxo.R script

# SILVA confidence scores ----
# see older commit
# sometimes NA in taxonomic level but corresponding confidence >0.8 ?????


#Table formatting ----

format_taxo_table_pr2 <- function(refDB_project_taxo) {
  refDB_project_taxo |> 
    unite(col=pr2_dada2_taxonomy, Domain:Species, sep=";") |>
    unite(col=pr2_dada2_allConfidences, domain_confidence:species_confidence, sep=";") |> 
    select(ASV_ID, pr2_dada2_taxonomy, confidence, pr2_dada2_allConfidences) |> 
    rename(pr2_dada2_confidence=confidence)
}

format_taxo_table_silva <- function(refDB_project_taxo) {
  refDB_project_taxo |> 
    unite(col=silva_dada2_taxonomy, Domain:Species, sep=";") |>
    unite(col=silva_dada2_allConfidences, domain_confidence:species_confidence, sep=";") |> 
    select(ASV_ID, silva_dada2_taxonomy, confidence, silva_dada2_allConfidences) |> 
    rename(silva_dada2_confidence=confidence)
}



### Make consensus taxonomy between PR2 and SILVA ----

make_consensus_taxo <- function(taxonomy) {
  taxonomy |> 
    mutate(
      consensus_dada2_taxonomy = case_when(
        str_detect(pr2_dada2_taxonomy, "^Eukaryota") ~ pr2_dada2_taxonomy,
        str_detect(silva_dada2_taxonomy, "Mitochondria") ~ "Eukaryota:mito",
        str_detect(silva_dada2_taxonomy, "^Eukaryota|Chloroplast") ~ "conflict",
        str_detect(silva_dada2_taxonomy, "^Bacteria|^Archaea") ~ silva_dada2_taxonomy,
        pr2_dada2_taxonomy == "" | silva_dada2_taxonomy == "" ~ "unassigned",
        .default = NA
      ),
      consensus_dada2_confidence = case_when(
        str_detect(pr2_dada2_taxonomy, "^Eukaryota") ~ pr2_dada2_confidence,
        str_detect(silva_dada2_taxonomy, "Mitochondria") ~ silva_dada2_confidence,
        str_detect(silva_dada2_taxonomy, "^Eukaryota|Chloroplast") ~ NA,
        str_detect(silva_dada2_taxonomy, "^Bacteria|^Archaea") ~ silva_dada2_confidence,
        pr2_dada2_taxonomy == "" | silva_dada2_taxonomy == "" ~ NA,
        .default = NA
      ),
      consensus_db = case_when(
        consensus_dada2_taxonomy==pr2_dada2_taxonomy ~ "pr2",
        consensus_dada2_taxonomy==silva_dada2_taxonomy ~ "silva",
        consensus_dada2_taxonomy=="Eukaryota:mito" ~ "-",
        consensus_dada2_taxonomy=="conflict" ~ "-",
        consensus_dada2_taxonomy=="unassigned" ~ "-",
        .default = NA
      )
    )
}



## Consensus taxonomy for repeated ASVs

manage_repeated_ASV <- function(consensus_taxo){
  
  # Vector of all duplicated ASVs
  dup <- unique(consensus_taxo$ASV_ID[duplicated(consensus_taxo$ASV_ID)])
  
  # Add columns of booleans
  #  duplicate: indicates whether the ASV is present in more than one group (TRUE) or unique to a group (FALSE)
  #  same_consensus_taxo: FALSE if consensus taxo differ between groups for the ASV
  #  same_consensus_confidence: FALSE if consensus confidence differ between groups for the ASV
  taxo <- consensus_taxo |>
    mutate(duplicate = ifelse(ASV_ID %in% dup, "TRUE", "FALSE" )) |>
    mutate(same_consensus_taxo = n_distinct(
      ASV_ID, consensus_dada2_taxonomy) == 1, .by = "ASV_ID") |> 
    mutate(same_consensus_confidence = n_distinct(
      ASV_ID, consensus_dada2_confidence) == 1, .by = "ASV_ID")
  
  # Different consensus taxonomies, keep the shortest one ---
  taxo_conflicts_solved <- taxo |> 
    filter(same_consensus_taxo=="FALSE") |> 
    mutate(nb_NA = str_count(consensus_dada2_taxonomy, "NA")) |> 
    group_by(ASV_ID) |> 
    slice_max(nb_NA, with_ties = FALSE) |> 
    select(! nb_NA)
  
  # Same consensus taxo but different confidences, keep the smallest confidence ----
  confidence_conflicts_solved <- taxo |> 
    filter(same_consensus_taxo=="TRUE" & same_consensus_confidence=="FALSE") |> 
    group_by(ASV_ID) |> 
    slice_min(consensus_dada2_confidence)
  
  
  duplicate_without_conflict <- taxo |> 
    filter(duplicate=="TRUE" & same_consensus_taxo=="TRUE" & same_consensus_confidence=="TRUE") |> 
    group_by(ASV_ID) |> 
    slice_head()
  
  not_duplicated <- filter(taxo, duplicate=="FALSE")
  
  consensus_taxo <- rbind(not_duplicated, confidence_conflicts_solved,
                                    taxo_conflicts_solved, duplicate_without_conflict)
 
}



## Get conflict info on the domain level ----

domain_conflict <- function(pr2_silva_joined_taxonomy_table){
  pr2_silva_joined_taxonomy_table |>
    mutate(pr2_dada2_taxonomy_domain = str_extract(pr2_dada2_taxonomy, "^[^;]+")) |> 
    mutate(silva_dada2_taxonomy_domain = str_extract(silva_dada2_taxonomy, "^[^;]+")) |> 
    filter(pr2_dada2_taxonomy_domain != silva_dada2_taxonomy_domain) |> 
    filter(
      !(pr2_dada2_taxonomy_domain=="Eukaryota:mito" & str_detect(silva_dada2_taxonomy, "Mitochondria")),
      !(pr2_dada2_taxonomy_domain=="Eukaryota:plas" & str_detect(silva_dada2_taxonomy, "Chloroplast")),
      pr2_dada2_taxonomy_domain!="Eukaryota:nucl",
      pr2_dada2_taxonomy_domain!="NA",
      silva_dada2_taxonomy_domain!="NA"
    ) |> 
    select(ASV_ID, pr2_dada2_taxonomy_domain, silva_dada2_taxonomy_domain, pr2_dada2_taxonomy, silva_dada2_taxonomy)
}
