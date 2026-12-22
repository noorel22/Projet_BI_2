/* =============================================================================
   Incidents_ODS : zone de préparation du projet BI 02 (gestion des incidents)
   -----------------------------------------------------------------------------
   9 tables :
     - stg_Enquetes_Satisfaction : copie brute du CSV (staging)
     - ods_Wilaya, ods_Commune, ods_Site, ods_Categorie_Panne, ods_Equipement,
       ods_Ticket_Incident : copie des 6 tables de Incidents_OLTP, sans jointure
     - ods_Enquete : enquêtes nettoyées et typées, prêtes pour le DWH
     - ods_Rejet : lignes du CSV écartées (rejet ou quarantaine), avec leur motif


   Ordre d'exécution dans SSMS:
     1) ce script   2) ETL_Log_Setup.sql   3) ETL_Log_Simple.sql
   Réexécutable : supprime la base si elle existe déjà, journal ETL compris
   (il faut alors relancer les deux scripts de journal).
   ============================================================================= */

/* ---------------------------------------------------------------------------
                              Création de la base 
   --------------------------------------------------------------------------- */
USE master;
GO
-- Si la base existe déjà : on coupe les connexions en cours pour pouvoir la supprimer, ce qui rend le script réexécutable.
IF DB_ID('Incidents_ODS') IS NOT NULL
BEGIN
    ALTER DATABASE Incidents_ODS SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE Incidents_ODS;
END
GO
-- créer la base de données
CREATE DATABASE Incidents_ODS;
GO
USE Incidents_ODS;
GO

/* 1. STAGING : copie brute du CSV « enquetes_satisfaction_externes.csv » pour le nettoyer ensuite */

CREATE TABLE stg_Enquetes_Satisfaction (
    IDLigne           INT IDENTITY(1,1) NOT NULL,   -- numéro de ligne attribué automatiquement
    Ref_Enquete       NVARCHAR(50)  NULL,   -- peut être en double 
    Ref_Ticket        NVARCHAR(50)  NULL,   -- peut contenir espaces, minuscules, références inconnues
    Date_Enquete      NVARCHAR(50)  NULL,   -- peut avoir des incohérences de formats 
    Canal             NVARCHAR(50)  NULL,
    Note_Satisfaction NVARCHAR(50)  NULL,   -- peut être un texte au lieu d'un entier
    Delai_Rappel_Min  NVARCHAR(50)  NULL,
    Commentaire       NVARCHAR(200) NULL,   -- peut être vide ou invalide
    Statut_Enquete    NVARCHAR(50)  NULL,   -- peut contenir espaces ou casse variable
    NomFichier        NVARCHAR(260) NOT NULL
        CONSTRAINT DF_stgEnq_Fichier DEFAULT (N'enquetes_satisfaction_externes.csv'),  -- la source de données pour la traçabilité
    CONSTRAINT PK_stg_Enquetes_Satisfaction PRIMARY KEY (IDLigne) -- IDLigne est la seule clé, car Ref_Enquete peut être en double.
);

/* ---------------------------------------------------------------------------
   2. ODS : copie des 6 tables de Incidents_OLTP, sans transformation
   Même ordre de création que l'OLTP (à cause des FK) :
   Wilaya -> Commune -> Site -> Equipement ; Categorie_Panne ; Ticket_Incident
   --------------------------------------------------------------------------- */

-- ods_Wilaya : table la plus haute de la hiérarchie géographique
CREATE TABLE ods_Wilaya (
    code_wilaya  INT          NOT NULL,
    nom_wilaya   NVARCHAR(50) NOT NULL,
    CONSTRAINT PK_ods_Wilaya      PRIMARY KEY (code_wilaya),
    CONSTRAINT UQ_ods_Wilaya_Nom  UNIQUE (nom_wilaya)
);

-- ods_Commune : rattachée à une wilaya 
CREATE TABLE ods_Commune (
    code_commune INT          NOT NULL,
    nom_commune  NVARCHAR(50) NOT NULL,
    code_wilaya  INT          NOT NULL,
    CONSTRAINT PK_ods_Commune        PRIMARY KEY (code_commune),
    CONSTRAINT UQ_ods_Commune_Nom    UNIQUE (code_wilaya, nom_commune),
    CONSTRAINT FK_ods_Commune_Wilaya FOREIGN KEY (code_wilaya) REFERENCES ods_Wilaya (code_wilaya)
);

-- ods_Site : rattaché à une commune
CREATE TABLE ods_Site (
    id_site     INT           NOT NULL,
    nom_site    NVARCHAR(100) NOT NULL,
    type_site   NVARCHAR(30)  NOT NULL,
    adresse     NVARCHAR(200) NOT NULL,
    code_commune INT          NOT NULL,
    CONSTRAINT PK_ods_Site         PRIMARY KEY (id_site),
    CONSTRAINT UQ_ods_Site_Nom     UNIQUE (nom_site),
    CONSTRAINT FK_ods_Site_Commune FOREIGN KEY (code_commune) REFERENCES ods_Commune (code_commune)
);

-- ods_Equipement : installé sur un site
CREATE TABLE ods_Equipement (
    id_equipement    INT           NOT NULL,
    nom_equipement   NVARCHAR(100) NOT NULL,   -- convention TYPE-SITE-NN
    type_equipement  NVARCHAR(50)  NOT NULL,
    id_site          INT           NOT NULL,
    CONSTRAINT PK_ods_Equipement      PRIMARY KEY (id_equipement),
    CONSTRAINT UQ_ods_Equipement_Nom  UNIQUE (nom_equipement),
    CONSTRAINT FK_ods_Equipement_Site FOREIGN KEY (id_site) REFERENCES ods_Site (id_site)
);

-- ods_Categorie_Panne : table de référence
CREATE TABLE ods_Categorie_Panne (
    id_categorie       INT          NOT NULL,
    libelle_categorie  NVARCHAR(50) NOT NULL,
    CONSTRAINT PK_ods_Categorie_Panne   PRIMARY KEY (id_categorie),
    CONSTRAINT UQ_ods_Categorie_Libelle UNIQUE (libelle_categorie)
);


-- ods_Ticket_Incident : dépend d'ods_Equipement et d'ods_Categorie_Panne
CREATE TABLE ods_Ticket_Incident (
    ref_ticket      VARCHAR(7)      NOT NULL,  
    id_equipement   INT             NOT NULL,
    id_categorie    INT             NOT NULL,
    date_detection  DATETIME2(0)    NOT NULL,
    date_cloture    DATETIME2(0)    NULL,       
    gravite         VARCHAR(10)     NOT NULL,
    etat            VARCHAR(10)     NOT NULL,
    CONSTRAINT PK_ods_Ticket_Incident   PRIMARY KEY (ref_ticket),
    CONSTRAINT FK_ods_Ticket_Equipement FOREIGN KEY (id_equipement) REFERENCES ods_Equipement (id_equipement),
    CONSTRAINT FK_ods_Ticket_Categorie  FOREIGN KEY (id_categorie)  REFERENCES ods_Categorie_Panne (id_categorie)
);

-- ods_Enquete : enquêtes de satisfaction nettoyées
-- Créée après ods_Ticket_Incident car elle y fait référence.
CREATE TABLE ods_Enquete (
    Ref_Enquete        VARCHAR(10)   NOT NULL,
    Ref_Ticket         VARCHAR(7)    NOT NULL,   -- normalisé 
    Date_Enquete       DATE          NOT NULL,   -- converti en date
    Canal              NVARCHAR(20)  NOT NULL,
    Note_Satisfaction  TINYINT       NOT NULL,
    Delai_Rappel_Min   INT           NOT NULL,
    Commentaire        NVARCHAR(100) NOT NULL,   -- 'Non renseigné' si vide ou invalide
    Statut_Enquete     NVARCHAR(10)  NOT NULL,   -- normalisé
    NomFichier         NVARCHAR(260) NOT NULL
        CONSTRAINT DF_odsEnq_Fichier DEFAULT (N'enquetes_satisfaction_externes.csv'), -- on garde toujours la source
    CONSTRAINT PK_ods_Enquete        PRIMARY KEY (Ref_Enquete),         -- la clé primaire est Ref_Enquete après nettoyage
    CONSTRAINT FK_ods_Enquete_Ticket FOREIGN KEY (Ref_Ticket) REFERENCES ods_Ticket_Incident (ref_ticket), -- relier avec la table ticket 
    -- ajouter des contraintes pour assurer des données cohérentes dans cette table 
    CONSTRAINT CK_ods_Enquete_Canal  CHECK (Canal COLLATE Latin1_General_CS_AS IN (N'Email', N'Téléphone', N'Web')),
    CONSTRAINT CK_ods_Enquete_Note   CHECK (Note_Satisfaction BETWEEN 1 AND 5),
    CONSTRAINT CK_ods_Enquete_Delai  CHECK (Delai_Rappel_Min >= 0)
);

/* ---------------------------------------------------------------------------
   3. Rejets : lignes du CSV écartées, avec le motif, pour garder une trace.
   REJET = écartée définitivement, comme les doublons
   QUARANTAINE = mise de côté pour vérification, comme les tickets inconnus
   --------------------------------------------------------------------------- */
CREATE TABLE ods_Rejet (
    IDRejet      INT IDENTITY(1,1) NOT NULL,
    run_id       INT           NULL,        -- rempli automatiquement par le journal ETL (ETL_Log_Simple.sql)
    NomFichier   NVARCHAR(260) NOT NULL     -- la source de la ligne rejetée 
        CONSTRAINT DF_odsRejet_Fichier DEFAULT (N'enquetes_satisfaction_externes.csv'),
    Ref_Enquete  NVARCHAR(50)  NULL,        -- en texte et nullable, car la référence peut elle-même être invalide
    LigneBrute   NVARCHAR(500) NULL,        -- la ligne d'origine, recollée
    MotifRejet   NVARCHAR(100) NOT NULL,   
    action       VARCHAR(12)   NOT NULL,    -- 'REJET' ou 'QUARANTAINE'
    code_regle   VARCHAR(5)    NOT NULL,    -- R01 à R11, voir etl.Rule_Catalog
    DateRejet    DATETIME2(0)  NOT NULL     -- timestamp
        CONSTRAINT DF_odsRejet_Date DEFAULT (SYSDATETIME()),
    CONSTRAINT PK_ods_Rejet        PRIMARY KEY (IDRejet),
    CONSTRAINT CK_ods_Rejet_Action CHECK (action IN ('REJET', 'QUARANTAINE'))
);

GO
-- message de confirmation
PRINT 'Incidents_ODS créée : 9 tables vides (1 staging, 7 ODS, 1 table de rejets).';
GO