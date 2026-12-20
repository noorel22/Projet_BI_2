/* Ce script permet de créer la base de données Incidents_DW qui représente le Data Warehouse du projet.

   Il permet de créer les deux tables de faits : Fait_Satisfaction et Fait_Incident avec 6 dimensions.
   Toutes les tables sont vides, et seront remplies par le processus ETL.
   Ce script est réexécutable car il supprime la base si elle existe déjà.

*/


-- ***** Création de la base de données Incidents_DW ******
USE master;
GO
IF DB_ID('Incidents_DW') IS NOT NULL -- on vérifie si la base de donnée existe
BEGIN
    ALTER DATABASE Incidents_DW SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE Incidents_DW; -- on supprime la base de données si elle existe déja 
END
GO
CREATE DATABASE Incidents_DW; -- on crée la base de données 
GO
USE Incidents_DW;
GO

-- ***** Création des dimensions communes aux deux tables de faits ******

-- Création de la dimension Dim_Temps (dimension commune aux deux tables de faits)
CREATE TABLE Dim_Temps (
    id_date       INT          NOT NULL,     
    date_complete DATE         NOT NULL,
    jour          TINYINT      NOT NULL,
    num_mois      TINYINT      NOT NULL,
    nom_mois      NVARCHAR(20) NOT NULL,
    annee         SMALLINT     NOT NULL,
    mois_key      INT          NOT NULL,           -- AAAAMM
    CONSTRAINT PK_Dim_Temps PRIMARY KEY (id_date),
    CONSTRAINT UQ_Dim_Temps_Date UNIQUE (date_complete)
);


-- Création de la dimension Dim_Site (dimension commune aux deux tables de faits)
CREATE TABLE Dim_Site (
    id_site        INT IDENTITY(1,1) NOT NULL,     -- clé de substitution 
    id_site_source INT           NOT NULL,         -- clé naturelle (métier) 
    nom_site       NVARCHAR(100) NOT NULL,
    type_site      NVARCHAR(30)  NOT NULL,
    adresse        NVARCHAR(200) NOT NULL,
    code_commune   INT           NOT NULL,
    commune        NVARCHAR(50)  NOT NULL,
    code_wilaya    INT           NOT NULL,
    wilaya         NVARCHAR(50)  NOT NULL,
    CONSTRAINT PK_Dim_Site PRIMARY KEY (id_site),
    CONSTRAINT UQ_Dim_Site_BK UNIQUE (id_site_source)
);

-- Création de la dimension Dim_Categorie (dimension commune aux deux tables de faits)
CREATE TABLE Dim_Categorie (
    id_categorie        INT IDENTITY(1,1) NOT NULL, -- clé de substitution
    id_categorie_source INT          NOT NULL,      -- clé naturelle (métier) 
    nom_categorie       NVARCHAR(50) NOT NULL,      
    CONSTRAINT PK_Dim_Categorie PRIMARY KEY (id_categorie),
    CONSTRAINT UQ_Dim_Categorie_BK UNIQUE (id_categorie_source)
);

 -- ***** Création des dimensions propres à la table Fait_Incident *******


-- Création de la dimension Dim_Equipement
CREATE TABLE Dim_Equipement (
    id_equipement        INT IDENTITY(1,1) NOT NULL, -- clé de substitution
    id_equipement_source INT           NOT NULL,     -- clé naturelle (métier) 
    nom_equipement       NVARCHAR(100) NOT NULL,
    type_equipement      NVARCHAR(50)  NOT NULL,
    CONSTRAINT PK_Dim_Equipement PRIMARY KEY (id_equipement),
    CONSTRAINT UQ_Dim_Equipement_BK UNIQUE (id_equipement_source)
);


-- Création de la dimension Dim_Gravite
CREATE TABLE Dim_Gravite (
    id_gravite      TINYINT IDENTITY(1,1) NOT NULL, -- clé de substitution
    libelle_gravite VARCHAR(10) NOT NULL,           -- clé naturelle (métier) 
    CONSTRAINT PK_Dim_Gravite PRIMARY KEY (id_gravite),
    CONSTRAINT UQ_Dim_Gravite_BK UNIQUE (libelle_gravite)
);

-- Création de la dimension Dim_Etat
CREATE TABLE Dim_Etat (
    id_etat      TINYINT IDENTITY(1,1) NOT NULL,  -- clé de substitution
    libelle_etat VARCHAR(10) NOT NULL,              -- clé naturelle (métier) 
    CONSTRAINT PK_Dim_Etat PRIMARY KEY (id_etat),
    CONSTRAINT UQ_Dim_Etat_BK UNIQUE (libelle_etat)
);




   -- ***** Création de la table Fait_Incident ******
CREATE TABLE Fait_Incident (
    ref_ticket           VARCHAR(7) NOT NULL,       -- format TCK-NNN
    id_date_detection    INT      NOT NULL,
    id_date_cloture      INT      NULL,
    id_site              INT      NOT NULL,
    id_categorie         INT      NOT NULL,
    id_equipement        INT      NOT NULL,
    id_gravite           TINYINT  NOT NULL,
    id_etat              TINYINT  NOT NULL,
    delai_resolution_min INT      NULL, -- delai_resolution_min est en minutes pour obtenir la durée réelle de la résolution, car si c'était en jours on aurait 0 si date_detection et date_cloture sont dans le même jour
    nombre_incident      TINYINT  NOT NULL DEFAULT 1,
    CONSTRAINT PK_Fait_Incident PRIMARY KEY (ref_ticket),
    CONSTRAINT FK_FI_Detection  FOREIGN KEY (id_date_detection) REFERENCES Dim_Temps(id_date),
    CONSTRAINT FK_FI_Cloture    FOREIGN KEY (id_date_cloture)   REFERENCES Dim_Temps(id_date),
    CONSTRAINT FK_FI_Site       FOREIGN KEY (id_site)           REFERENCES Dim_Site(id_site),
    CONSTRAINT FK_FI_Categorie  FOREIGN KEY (id_categorie)      REFERENCES Dim_Categorie(id_categorie),
    CONSTRAINT FK_FI_Equipement FOREIGN KEY (id_equipement)     REFERENCES Dim_Equipement(id_equipement),
    CONSTRAINT FK_FI_Gravite    FOREIGN KEY (id_gravite)        REFERENCES Dim_Gravite(id_gravite),
    CONSTRAINT FK_FI_Etat       FOREIGN KEY (id_etat)           REFERENCES Dim_Etat(id_etat),
    CONSTRAINT CK_FI_Delai      CHECK (delai_resolution_min IS NULL OR delai_resolution_min >= 0),
    CONSTRAINT CK_FI_Nombre     CHECK (nombre_incident = 1)
);


      -- ***** Création de la table Fait_Satisfaction ******
CREATE TABLE Fait_Satisfaction (
    Ref_Enquete       VARCHAR(10) NOT NULL,
    ref_ticket        VARCHAR(7)  NOT NULL,
    id_date           INT      NOT NULL,            -- date de l'enquête
    id_site           INT      NOT NULL,
    id_categorie      INT      NOT NULL,
    note_satisfaction TINYINT  NOT NULL,            -- 1 à 5
    nombre_enquete    TINYINT  NOT NULL DEFAULT 1,
    delai_rappel_min  INT      NOT NULL,            -- en minutes
    CONSTRAINT PK_Fait_Satisfaction PRIMARY KEY (Ref_Enquete),
    CONSTRAINT FK_FS_Date      FOREIGN KEY (id_date)      REFERENCES Dim_Temps(id_date),
    CONSTRAINT FK_FS_Site      FOREIGN KEY (id_site)      REFERENCES Dim_Site(id_site),
    CONSTRAINT FK_FS_Categorie FOREIGN KEY (id_categorie) REFERENCES Dim_Categorie(id_categorie),
    CONSTRAINT CK_FS_Note      CHECK (note_satisfaction BETWEEN 1 AND 5),
    CONSTRAINT CK_FS_Delai     CHECK (delai_rappel_min >= 0),
    CONSTRAINT CK_FS_Nombre    CHECK (nombre_enquete = 1)
);

-- **** Création d'index sur les clés étrangères pour faciliter les requêtes analytiques
CREATE INDEX IX_FI_Detection  ON Fait_Incident (id_date_detection);
CREATE INDEX IX_FI_Cloture    ON Fait_Incident (id_date_cloture);
CREATE INDEX IX_FI_Site       ON Fait_Incident (id_site);
CREATE INDEX IX_FI_Categorie  ON Fait_Incident (id_categorie);
CREATE INDEX IX_FI_Equipement ON Fait_Incident (id_equipement);
CREATE INDEX IX_FI_Gravite    ON Fait_Incident (id_gravite);
CREATE INDEX IX_FI_Etat       ON Fait_Incident (id_etat);
CREATE INDEX IX_FS_Date       ON Fait_Satisfaction (id_date);
CREATE INDEX IX_FS_Site       ON Fait_Satisfaction (id_site);
CREATE INDEX IX_FS_Categorie  ON Fait_Satisfaction (id_categorie);
CREATE INDEX IX_FS_Ticket     ON Fait_Satisfaction (ref_ticket);
GO

PRINT 'Incidents_DW créée : 6 dimensions et 2 tables de faits, toutes vides.';
GO
