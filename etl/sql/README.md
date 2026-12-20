# Scripts SQL : Projet BI 02 (gestion des incidents)

Exécutez ces scripts dans SSMS, dans l'ordre suivant :

1. 1_OLTP.sql              crée et remplit la base Incidents_OLTP
2. 2_Incidents_ODS.sql     crée la base Incidents_ODS (tables vides). ATTENTION : supprime la base si elle existe déjà
3. implementer_DW.sql      crée le Data Warehouse Incidents_DW (tables vides)
4. 3_ETL_Log_Setup.sql     crée les tables de journalisation ETL
5. 4_ETL_Log_Simple.sql    crée les commandes de journalisation utilisées par SSIS

Ouvrez ensuite le projet SSIS (Incident_ETL) et exécutez les packages.

Chaque package commence par :  EXEC etl.usp_Auto_Start 'Nom_du_Package'
et se termine par :            EXEC etl.usp_Auto_End

Le script verification_DW.sql est pour vérifier le bon chargement des tables de fait et dimensions dans le Data Warehouse.
