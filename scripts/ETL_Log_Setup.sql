/* =============================================================================
   JOURNAL ETL : CONFIGURATION
   À exécuter UNE SEULE FOIS dans SSMS, après Incidents_ODS.sql (qui crée dbo.ods_Rejet).

   But : garder une trace de chaque exécution de l'ETL pour prouver ce qui s'est passé.

   Tables créées :
     etl.Run_Log          une ligne par exécution du package (début, fin, SUCCES / ERREUR)
     etl.Step_Log         une ligne par étape d'un run (lignes lues / chargées / corrigées /
                          rejetées / en quarantaine)
     etl.Rule_Catalog     les règles de qualité des données (R01 à R07) et leur traitement
     etl.Correction_Log   valeur avant / après de chaque champ corrigé
   (les lignes rejetées ou en quarantaine sont dans dbo.ods_Rejet)

   Fonctionnement : le package SSIS appelle les procédures de ETL_Log_Procedure.sql :
     début du package  ->  usp_Auto_Start   ouvre le run dans Run_Log
     fin du flow       ->  usp_Auto_Log     compte les lignes de chaque étape et appelle
                                            usp_Log_Step, qui écrit dans Step_Log
      fin du package   ->  usp_Auto_End     ferme le run (heure de fin + statut)
   ============================================================================= */

-- Tout ce qui suit est créé et stocké dans Incidents_ODS.
USE Incidents_ODS;
GO
-- Les tables de logs sont rangées dans un schéma "etl", un dossier à part des autres
-- tables de la base, ce qui évite les confusions et permet de les retrouver facilement.

-- On vérifie d'abord que le schéma n'existe pas, pour ne le créer qu'une seule fois, avec la commande EXEC.
IF SCHEMA_ID('etl') IS NULL EXEC('CREATE SCHEMA etl');
GO

/* ---------------------------------------------------------------------------
   1. Niveau run : une ligne à chaque exécution du package ETL
   --------------------------------------------------------------------------- */
-- On cherche la table avec son nom pour vérifier si elle existe déjà ('U' = table),
-- et on la crée seulement si elle n'existe pas.
IF OBJECT_ID('etl.Run_Log', 'U') IS NULL
CREATE TABLE etl.Run_Log (
    run_id      INT IDENTITY(1,1) PRIMARY KEY,   -- SQL Server incrémente l'id automatiquement
    package_name VARCHAR(60) NULL,               -- le package SSIS qui a lancé ce run
    -- si l'INSERT ne donne pas de start_time, SQL Server met la date et l'heure du serveur
    start_time  DATETIME2   NOT NULL DEFAULT SYSDATETIME(),
    -- peut rester vide : si le package plante avant la fin
    end_time    DATETIME2   NULL,
    -- un run démarre à 'EN_COURS' puis passe à SUCCES ou ERREUR,
    -- on ne doit pas laisser cette valeur vide : il faut toujours un statut
    status      VARCHAR(10) NOT NULL DEFAULT 'EN_COURS'      -- EN_COURS / SUCCES / ERREUR
);
GO

/* ---------------------------------------------------------------------------
   2. Niveau étape : une ligne par étape d'un run
   --------------------------------------------------------------------------- */
IF OBJECT_ID('etl.Step_Log', 'U') IS NULL
CREATE TABLE etl.Step_Log (
    step_id           INT IDENTITY(1,1) PRIMARY KEY,
    -- Clé étrangère vers la table Run_log: chaque étape doit appartenir à un run existant.
    run_id            INT            NOT NULL REFERENCES etl.Run_Log (run_id),
    step_name         VARCHAR(60)    NOT NULL, -- nom de l'etape
    source_name       VARCHAR(60)    NULL,   -- d'où viennent les données (la table source)
    target_name       VARCHAR(60)    NULL,   -- où elles sont allées ( la table destination)
    -- Les compteurs : NULL = le compteur n'est pas pertinent pour cette étape.
    rows_read         INT            NULL,   -- lignes de la table source
    rows_loaded       INT            NULL,   -- lignes de la table cible
    rows_corrected    INT            NULL,   -- lignes corrigées
    rows_rejected     INT            NULL,   -- lignes écartées définitivement
    rows_quarantined  INT            NULL    -- lignes mises de côté pour vérification
);
GO

/* ---------------------------------------------------------------------------
   3. Règles de qualité des données
   --------------------------------------------------------------------------- */
-- Table de référence pour documenter les règles de nettoyage: une ligne par règle de nettoyage. 
IF OBJECT_ID('etl.Rule_Catalog', 'U') IS NULL
CREATE TABLE etl.Rule_Catalog (
    code_regle   VARCHAR(5)    PRIMARY KEY,     -- 'R01' ... 'R07'
    description  NVARCHAR(200) NOT NULL,
    action       VARCHAR(12)   NOT NULL CHECK (action IN ('CORRECTION', 'REJET', 'QUARANTAINE')) -- 3 actions possibles 
);
GO

-- Remplir le catalogue seulement s'il est vide
IF NOT EXISTS (SELECT 1 FROM etl.Rule_Catalog)
INSERT INTO etl.Rule_Catalog (code_regle, description, action) VALUES
    ('R01', N'Doublon exact d''une enquête conservée',                        'REJET'),
    ('R02', N'Même référence d''enquête avec des données différentes',        'QUARANTAINE'),
    ('R03', N'Ticket absent du référentiel ODS (ex. UNKNOWN-999)',            'QUARANTAINE'),
    ('R04', N'Harmonisation : Ref_Ticket avec espaces ou minuscules',         'CORRECTION'),
    ('R05', N'Harmonisation : Statut_Enquete avec espaces ou minuscules',     'CORRECTION'),
    ('R06', N'Valeur manquante : commentaire vide ou absent',                 'CORRECTION'),
    ('R07', N'Commentaire numérique remplacé par Non renseigné',              'CORRECTION');
GO
GO


/* 4. Table pour sauvegarder les valeurs avant / après des lignes corrigées  */
IF OBJECT_ID('etl.Correction_Log', 'U') IS NULL
CREATE TABLE etl.Correction_Log (
    id            INT IDENTITY(1,1) PRIMARY KEY,
    run_id        INT           NOT NULL  REFERENCES etl.Run_Log (run_id), -- quel run a fait la correction (clé étrangère vers Run_Log)
    ref_enquete   VARCHAR(20)   NULL,            -- quelle enquête a été corrigée
    champ         VARCHAR(30)   NOT NULL,        -- quelle colonne
    valeur_avant  NVARCHAR(200) NULL,            -- valeur AVANT 
    valeur_apres  NVARCHAR(200) NULL,            -- valeur APRÈS 
    code_regle    VARCHAR(5)    NOT NULL REFERENCES etl.Rule_Catalog (code_regle), -- Clé étrangère vers le catalogue :
                                                                                   -- récupérer le code de la règle.
    date_correction DATETIME2   NOT NULL DEFAULT SYSDATETIME()
);
GO

/* ---------------------------------------------------------------------------
   5. Procédures
   --------------------------------------------------------------------------- */
-- Procédure qui écrit une ligne dans etl.Step_Log (une ligne par étape de l'ETL).
-- Elle est appelée par usp_Auto_Log, qui lui donne le nom de l'étape et les compteurs.

-- La créer, ou remplacer son code si elle existe déjà.
CREATE OR ALTER PROCEDURE etl.usp_Log_Step
    -- Les paramètres de cette procédure correspondent aux colonnes de la table etl.Step_Log.
    -- Seuls @run_id et @step_name sont obligatoires, les autres sont facultatifs (valeur par défaut).
    @run_id            INT,
    @step_name         VARCHAR(60),
    @source_name       VARCHAR(60)    = NULL,
    @target_name       VARCHAR(60)    = NULL,
    @rows_read         INT            = NULL,
    @rows_loaded       INT            = NULL,
    @rows_corrected    INT            = NULL,
    @rows_rejected     INT            = NULL,
    @rows_quarantined  INT            = NULL
AS
-- Corps de la procédure
BEGIN
    SET NOCOUNT ON; -- Désactive le message "n lignes affectées" pour avoir des résultats plus lisibles
    -- Insère dans la table les valeurs passées en paramètres
    INSERT INTO etl.Step_Log (run_id, step_name, source_name, target_name,
                              rows_read, rows_loaded, rows_corrected, rows_rejected, rows_quarantined)
    VALUES (@run_id, @step_name, @source_name, @target_name,
            @rows_read, @rows_loaded, @rows_corrected, @rows_rejected, @rows_quarantined);
END;
GO

/* ---------------------------------------------------------------------------
   Vérification après l'exécution de ce script
   --------------------------------------------------------------------------- */
SELECT * FROM etl.Rule_Catalog;     -- afficher les 7 règles
GO