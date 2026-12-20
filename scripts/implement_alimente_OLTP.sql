/* =============================================================================
   Incidents_OLTP : base opérationnelle du projet
   -----------------------------------------------------------------------------
   Ce script crée la base et ses 6 tables, puis les alimente.
   Les commentaires RGx renvoient aux règles de gestion du rapport.
   Le script peut être réexécuté : il supprime la base si elle existe déjà.
   -----------------------------------------------------------------------------*/



/* ---------------------------------------------------------------------------
                        Création de la base de données
   --------------------------------------------------------------------------- */

-- La création se fait dans la base de données principale de SSMS : « master »
USE master;
GO

IF DB_ID('Incidents_OLTP') IS NOT NULL
    -- Si la table existe déja
BEGIN
    -- Fermer les connexions actives pour pouvoir supprimer la base
    ALTER DATABASE Incidents_OLTP SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE Incidents_OLTP;  -- Supprimer la BD existante
END
GO
-- Créer une nouvelle BD
CREATE DATABASE Incidents_OLTP;
GO

/* ---------------------------------------------------------------------------
                               Création des tables
   --------------------------------------------------------------------------- */
-- La création des tables se fera dans la BD créée à l'étape précédente
USE Incidents_OLTP;
GO

-- La création se fera dans un ordre précis, en respectant les contraintes de clés étrangères

/* ---------------------------------------------------------------------------
   1. Organisation géographique (RG1, RG2)
   --------------------------------------------------------------------------- */
CREATE TABLE Wilaya (
    code_wilaya  INT          NOT NULL,   
    nom_wilaya   NVARCHAR(50) NOT NULL,
    CONSTRAINT CK_Wilaya_Code CHECK (code_wilaya BETWEEN 1 AND 69),   -- vérification de cohérence du code
    CONSTRAINT PK_Wilaya      PRIMARY KEY (code_wilaya),              -- code officiel de la wilaya = identifiant
    CONSTRAINT UQ_Wilaya_Nom  UNIQUE (nom_wilaya)                     -- RG2 : nom de wilaya unique
);

CREATE TABLE Commune (
    code_commune INT          NOT NULL,   -- code ONS de la commune = identifiant
    nom_commune  NVARCHAR(50) NOT NULL,
    code_wilaya  INT          NOT NULL,   -- RG1: une commune dans une seule wilaya (1,1) 
    CONSTRAINT PK_Commune         PRIMARY KEY (code_commune),
    -- vérification de cohérence du code : la commune appartient à la bonne wilaya
    CONSTRAINT CK_Commune_Code    CHECK (code_commune / 100 = code_wilaya),
    CONSTRAINT UQ_Commune_Nom     UNIQUE (code_wilaya, nom_commune),   -- RG2 : nom unique au sein de la wilaya
    CONSTRAINT FK_Commune_Wilaya  FOREIGN KEY (code_wilaya) REFERENCES Wilaya (code_wilaya)
);

/* ---------------------------------------------------------------------------
   2. Sites et équipements (RG1, RG3, RG4)
   --------------------------------------------------------------------------- */
CREATE TABLE Site (
    id_site     INT            NOT NULL,
    nom_site    NVARCHAR(100)  NOT NULL,
    type_site   NVARCHAR(30)   NOT NULL,
    adresse     NVARCHAR(200)  NOT NULL,
    code_commune INT           NOT NULL,   -- RG1: un site dans une seule commune (1,1)
    CONSTRAINT PK_Site         PRIMARY KEY (id_site),
    CONSTRAINT CK_Site_Type    CHECK (type_site IN (N'Campus', N'Centre de formation', N'Bureau', N'Laboratoire')),  -- RG4 : quatre types de site uniquement
    CONSTRAINT FK_Site_Commune FOREIGN KEY (code_commune) REFERENCES Commune (code_commune) 
);

CREATE TABLE Equipement (
    id_equipement    INT           NOT NULL,
    nom_equipement   NVARCHAR(100) NOT NULL,   -- convention TYPE-SITE-NN
    type_equipement  NVARCHAR(50)  NOT NULL,
    id_site          INT           NOT NULL,   -- Héberger : un équipement dans un seul site (1,1)
    CONSTRAINT PK_Equipement      PRIMARY KEY (id_equipement),
    CONSTRAINT UQ_Equipement_Nom  UNIQUE (nom_equipement),      -- RG3 : nom d'équipement unique
    CONSTRAINT FK_Equipement_Site FOREIGN KEY (id_site) REFERENCES Site (id_site)
);

/* ---------------------------------------------------------------------------
   3. Catégories de panne et tickets d'incident (RG5 à RG11)
   --------------------------------------------------------------------------- */
CREATE TABLE Categorie_Panne (
    id_categorie       INT          NOT NULL,
    libelle_categorie  NVARCHAR(50) NOT NULL,
    CONSTRAINT PK_Categorie_Panne  PRIMARY KEY (id_categorie),
    CONSTRAINT UQ_Categorie_Libelle UNIQUE (libelle_categorie)
);

CREATE TABLE Ticket_Incident (
    ref_ticket      VARCHAR(7)  NOT NULL,   -- format TCK-NNN (RG5)
    id_equipement   INT         NOT NULL,   -- Concerner : un ticket porte sur un seul équipement (1,1)
    id_categorie    INT         NOT NULL,   -- Classer : un ticket dans une seule catégorie (1,1)
    date_detection  DATETIME2(0)       NOT NULL, 
    date_cloture    DATETIME2(0)       NULL,       -- renseignée si CLOTURE (RG8)
    gravite         VARCHAR(10) NOT NULL,
    etat            VARCHAR(10) NOT NULL,
    CONSTRAINT PK_Ticket_Incident PRIMARY KEY (ref_ticket),
    CONSTRAINT FK_Ticket_Equipement FOREIGN KEY (id_equipement) REFERENCES Equipement (id_equipement),
    CONSTRAINT FK_Ticket_Categorie  FOREIGN KEY (id_categorie)  REFERENCES Categorie_Panne (id_categorie),
    -- RG5 : référence unique (clé primaire), format TCK-NNN, numéro de 001 à 060
    CONSTRAINT CK_Ticket_Ref CHECK (ref_ticket LIKE 'TCK-[0-9][0-9][0-9]' AND TRY_CAST(SUBSTRING(ref_ticket, 5, 3) AS INT) BETWEEN 1 AND 60),
    -- RG6 : date de détection entre le 01/01/2026 et le 30/06/2026
    CONSTRAINT CK_Ticket_Detection CHECK (date_detection >= '2026-01-01' AND date_detection < '2026-07-01'),
    -- RG7 : trois états uniquement
    CONSTRAINT CK_Ticket_Etat CHECK (etat IN ('OUVERT', 'EN_COURS', 'CLOTURE')),
    -- RG8 et RG9 : date de clôture renseignée si et seulement si l'état est CLOTURE
    CONSTRAINT CK_Ticket_Etat_Cloture CHECK ((etat = 'CLOTURE' AND date_cloture IS NOT NULL)
                                          OR (etat <> 'CLOTURE' AND date_cloture IS NULL)),
    -- RG10 : date de clôture >= date de détection
    CONSTRAINT CK_Ticket_Dates CHECK (date_cloture IS NULL OR date_cloture >= date_detection),
    -- RG11 : trois gravités uniquement
    CONSTRAINT CK_Ticket_Gravite CHECK (gravite IN ('FAIBLE', 'MOYENNE', 'ELEVEE'))
);

-- Index sur les colonnes de jointure et de filtrage par date
CREATE INDEX IX_Equipement_Site   ON Equipement (id_site);
CREATE INDEX IX_Ticket_Equipement ON Ticket_Incident (id_equipement);
CREATE INDEX IX_Ticket_Categorie  ON Ticket_Incident (id_categorie);
CREATE INDEX IX_Ticket_Detection  ON Ticket_Incident (date_detection);
CREATE INDEX IX_Commune_Wilaya    ON Commune (code_wilaya);
CREATE INDEX IX_Site_Commune      ON Site (code_commune);
GO

/* ---------------------------------------------------------------------------
   4. Alimentation des référentiels
   --------------------------------------------------------------------------- */
-- Wilayas et communes : uniquement celles où le centre est implanté
INSERT INTO Wilaya (code_wilaya, nom_wilaya) VALUES
    (15, N'Tizi Ouzou'),
    (13, N'Tlemcen');

INSERT INTO Commune (code_commune, nom_commune, code_wilaya) VALUES
    (1501, N'Tizi Ouzou', 15),
    (1547, N'Draâ Ben Khedda', 15),
    (1301, N'Tlemcen', 13),
    (1327, N'Maghnia', 13);

-- Les 7 sites
INSERT INTO Site (id_site, nom_site, type_site, adresse, code_commune) VALUES
    (1, N'Technopole', N'Campus', N'Route de Hasnaoua, 15000 Tizi Ouzou', 1501),
    (2, N'Kateb Yacine', N'Campus', N'Boulevard Kasri Ahmed, 15100 Draâ Ben Khedda', 1547),
    (3, N'Excellence', N'Centre de formation', N'Rue Ahmed Akouche, 15100 Draâ Ben Khedda', 1547),
    (4, N'Get Forward Institute', N'Centre de formation', N'Boulevard Colonel Lotfi, 13000 Tlemcen', 1301),
    (5, N'Direction Régionale Est', N'Bureau', N'Boulevard Krim Belkacem, 15000 Tizi Ouzou', 1501),
    (6, N'Direction Régionale Ouest', N'Bureau', N'Boulevard du 1er Novembre, 13001 Maghnia', 1327),
    (7, N'Bioclinic', N'Laboratoire', N'Boulevard Pasteur, 13000 Tlemcen', 1301);

-- Les 5 catégories de panne
INSERT INTO Categorie_Panne (id_categorie, libelle_categorie) VALUES
    (1, N'Réseau'),
    (2, N'Matériel'),
    (3, N'Logiciel'),
    (4, N'Sécurité'),
    (5, N'Alimentation électrique');

-- Les 53 équipements (convention TYPE-SITE-NN)
INSERT INTO Equipement (id_equipement, nom_equipement, type_equipement, id_site) VALUES
    ( 1, N'SW-TEC-01', N'Switch', 1),
    ( 2, N'SW-TEC-02', N'Switch', 1),
    ( 3, N'RT-TEC-01', N'Routeur', 1),
    ( 4, N'FW-TEC-01', N'Pare-feu', 1),
    ( 5, N'AP-TEC-01', N'Point d''accès Wi-Fi', 1),
    ( 6, N'AP-TEC-02', N'Point d''accès Wi-Fi', 1),
    ( 7, N'PC-TEC-01', N'Poste de travail', 1),
    ( 8, N'PC-TEC-02', N'Poste de travail', 1),
    ( 9, N'IMP-TEC-01', N'Imprimante', 1),
    (10, N'VP-TEC-01', N'Vidéoprojecteur', 1),
    (11, N'SW-KAT-01', N'Switch', 2),
    (12, N'RT-KAT-01', N'Routeur', 2),
    (13, N'AP-KAT-01', N'Point d''accès Wi-Fi', 2),
    (14, N'UPS-KAT-01', N'Onduleur', 2),
    (15, N'PC-KAT-01', N'Poste de travail', 2),
    (16, N'IMP-KAT-01', N'Imprimante', 2),
    (17, N'VP-KAT-01', N'Vidéoprojecteur', 2),
    (18, N'CAM-KAT-01', N'Caméra IP', 2),
    (19, N'SW-EXC-01', N'Switch', 3),
    (20, N'RT-EXC-01', N'Routeur', 3),
    (21, N'AP-EXC-01', N'Point d''accès Wi-Fi', 3),
    (22, N'PC-EXC-01', N'Poste de travail', 3),
    (23, N'IMP-EXC-01', N'Imprimante', 3),
    (24, N'VP-EXC-01', N'Vidéoprojecteur', 3),
    (25, N'TEL-EXC-01', N'Téléphone IP', 3),
    (26, N'SW-GFI-01', N'Switch', 4),
    (27, N'RT-GFI-01', N'Routeur', 4),
    (28, N'AP-GFI-01', N'Point d''accès Wi-Fi', 4),
    (29, N'PC-GFI-01', N'Poste de travail', 4),
    (30, N'IMP-GFI-01', N'Imprimante', 4),
    (31, N'VP-GFI-01', N'Vidéoprojecteur', 4),
    (32, N'TEL-GFI-01', N'Téléphone IP', 4),
    (33, N'SW-DRE-01', N'Switch', 5),
    (34, N'RT-DRE-01', N'Routeur', 5),
    (35, N'FW-DRE-01', N'Pare-feu', 5),
    (36, N'PC-DRE-01', N'Poste de travail', 5),
    (37, N'PC-DRE-02', N'Poste de travail', 5),
    (38, N'IMP-DRE-01', N'Imprimante', 5),
    (39, N'TEL-DRE-01', N'Téléphone IP', 5),
    (40, N'SW-DRO-01', N'Switch', 6),
    (41, N'RT-DRO-01', N'Routeur', 6),
    (42, N'PC-DRO-01', N'Poste de travail', 6),
    (43, N'IMP-DRO-01', N'Imprimante', 6),
    (44, N'TEL-DRO-01', N'Téléphone IP', 6),
    (45, N'SW-BIO-01', N'Switch', 7),
    (46, N'RT-BIO-01', N'Routeur', 7),
    (47, N'FW-BIO-01', N'Pare-feu', 7),
    (48, N'SRV-BIO-01', N'Serveur', 7),
    (49, N'SRV-BIO-02', N'Serveur', 7),
    (50, N'UPS-BIO-01', N'Onduleur', 7),
    (51, N'CAM-BIO-01', N'Caméra IP', 7),
    (52, N'PC-BIO-01', N'Poste de travail', 7),
    (53, N'IMP-BIO-01', N'Imprimante', 7);

/* ---------------------------------------------------------------------------
   5. Alimentation des 60 tickets (TCK-001 à TCK-060)
    La satisfaction n'est pas stockée dans l'OLTP : elle provient du fichier
   CSV et n'a de sens que pour un ticket clôturé (RG12)

   Commentaire de fin de ligne :                                                            site | date de la 1re enquête du CSV
   --------------------------------------------------------------------------- */
INSERT INTO Ticket_Incident (ref_ticket, id_equipement, id_categorie, date_detection, date_cloture, gravite, etat) VALUES
    ('TCK-001', 23, 2, '2026-01-05 11:51:00', '2026-01-08 16:23:00', 'MOYENNE', 'CLOTURE'), -- Excellence | 1re enquête CSV 11/01/2026
    ('TCK-002',  7, 3, '2026-01-08 12:46:00', '2026-01-12 16:18:00', 'MOYENNE', 'CLOTURE'), -- Technopole | 1re enquête CSV 16/01/2026
    ('TCK-003', 27, 1, '2026-01-13 15:53:00', '2026-01-18 15:39:00', 'MOYENNE', 'CLOTURE'), -- Get Forward Institute | 1re enquête CSV 21/01/2026
    ('TCK-004',  9, 2, '2026-01-11 11:58:00', '2026-01-21 12:51:00', 'FAIBLE', 'CLOTURE'), -- Technopole | 1re enquête CSV 26/01/2026
    ('TCK-005', 10, 2, '2026-01-13 12:20:00', '2026-01-25 16:17:00', 'MOYENNE', 'CLOTURE'), -- Technopole | 1re enquête CSV 31/01/2026
    ('TCK-006',  9, 2, '2026-01-20 13:00:00', '2026-02-01 10:37:00', 'MOYENNE', 'CLOTURE'), -- Technopole | 1re enquête CSV 05/02/2026
    ('TCK-007', 19, 2, '2026-01-28 09:34:00', '2026-02-05 15:51:00', 'FAIBLE', 'CLOTURE'), -- Excellence | 1re enquête CSV 10/02/2026
    ('TCK-008', 22, 3, '2026-01-01 12:03:00', '2026-01-01 15:44:00', 'MOYENNE', 'CLOTURE'), -- Excellence | 1re enquête CSV 06/01/2026
    ('TCK-009', 30, 3, '2026-01-01 13:22:00', '2026-01-07 14:14:00', 'MOYENNE', 'CLOTURE'), -- Get Forward Institute | 1re enquête CSV 11/01/2026
    ('TCK-010',  5, 1, '2026-01-12 14:46:00', '2026-01-15 10:35:00', 'ELEVEE', 'CLOTURE'), -- Technopole | 1re enquête CSV 16/01/2026
    ('TCK-011',  8, 3, '2026-01-14 08:48:00', '2026-01-18 12:48:00', 'FAIBLE', 'CLOTURE'), -- Technopole | 1re enquête CSV 21/01/2026
    ('TCK-012',  5, 1, '2026-01-21 10:35:00', '2026-01-22 10:12:00', 'MOYENNE', 'CLOTURE'), -- Technopole | 1re enquête CSV 26/01/2026
    ('TCK-013', 50, 5, '2026-01-22 08:46:00', '2026-01-26 13:35:00', 'MOYENNE', 'CLOTURE'), -- Bioclinic | 1re enquête CSV 31/01/2026
    ('TCK-014',  2, 1, '2026-01-29 14:54:00', '2026-02-03 16:35:00', 'FAIBLE', 'CLOTURE'), -- Technopole | 1re enquête CSV 05/02/2026
    ('TCK-015', 21, 2, '2026-02-05 13:55:00', '2026-02-09 14:24:00', 'ELEVEE', 'CLOTURE'), -- Excellence | 1re enquête CSV 10/02/2026
    ('TCK-016', 23, 3, '2026-02-11 08:21:00', '2026-02-12 14:04:00', 'ELEVEE', 'CLOTURE'), -- Excellence | 1re enquête CSV 15/02/2026
    ('TCK-017',  7, 3, '2026-02-15 16:22:00', '2026-02-17 12:22:00', 'MOYENNE', 'CLOTURE'), -- Technopole | 1re enquête CSV 20/02/2026
    ('TCK-018', 27, 1, '2026-02-17 16:13:00', '2026-02-22 12:51:00', 'MOYENNE', 'CLOTURE'), -- Get Forward Institute | 1re enquête CSV 25/02/2026
    ('TCK-019', 16, 3, '2026-02-18 13:34:00', '2026-02-23 15:18:00', 'MOYENNE', 'CLOTURE'), -- Kateb Yacine | 1re enquête CSV 02/03/2026
    ('TCK-020', 52, 3, '2026-03-05 13:32:00', '2026-03-05 15:35:00', 'ELEVEE', 'CLOTURE'), -- Bioclinic | 1re enquête CSV 07/03/2026
    ('TCK-021', 14, 5, '2026-03-09 13:19:00', '2026-03-09 14:24:00', 'ELEVEE', 'CLOTURE'), -- Kateb Yacine | 1re enquête CSV 12/03/2026
    ('TCK-022', 11, 2, '2026-03-09 08:07:00', '2026-03-15 16:05:00', 'ELEVEE', 'CLOTURE'), -- Kateb Yacine | 1re enquête CSV 17/03/2026
    ('TCK-023', 27, 1, '2026-03-17 08:32:00', '2026-03-17 10:24:00', 'ELEVEE', 'CLOTURE'), -- Get Forward Institute | 1re enquête CSV 22/03/2026
    ('TCK-024',  6, 1, '2026-03-15 08:30:00', '2026-03-22 09:18:00', 'FAIBLE', 'CLOTURE'), -- Technopole | 1re enquête CSV 27/03/2026
    ('TCK-025', 18, 1, '2026-03-24 09:37:00', '2026-03-25 16:30:00', 'MOYENNE', 'CLOTURE'), -- Kateb Yacine | 1re enquête CSV 01/04/2026
    ('TCK-026', 38, 1, '2026-03-31 10:03:00', '2026-04-02 14:07:00', 'MOYENNE', 'CLOTURE'), -- Direction Régionale Est | 1re enquête CSV 06/04/2026
    ('TCK-027', 36, 4, '2026-04-05 22:58:00', '2026-04-06 12:45:00', 'MOYENNE', 'CLOTURE'), -- Direction Régionale Est | 1re enquête CSV 11/04/2026
    ('TCK-028', 49, 4, '2026-04-06 07:47:00', '2026-04-06 09:50:00', 'ELEVEE', 'CLOTURE'), -- Bioclinic | 1re enquête CSV 16/04/2026
    ('TCK-029', 15, 3, '2026-04-13 12:25:00', '2026-04-14 10:59:00', 'MOYENNE', 'CLOTURE'), -- Kateb Yacine | 1re enquête CSV 21/04/2026
    ('TCK-030', 22, 3, '2026-04-12 13:27:00', '2026-04-19 11:30:00', 'MOYENNE', 'CLOTURE'), -- Excellence | 1re enquête CSV 26/04/2026
    ('TCK-031', 29, 3, '2026-04-13 12:15:00', '2026-04-26 09:02:00', 'FAIBLE', 'CLOTURE'), -- Get Forward Institute | 1re enquête CSV 01/05/2026
    ('TCK-032', 26, 1, '2026-04-29 13:39:00', '2026-05-03 09:43:00', 'FAIBLE', 'CLOTURE'), -- Get Forward Institute | 1re enquête CSV 06/05/2026
    ('TCK-033', 27, 1, '2026-05-05 13:35:00', '2026-05-05 15:18:00', 'ELEVEE', 'CLOTURE'), -- Get Forward Institute | 1re enquête CSV 11/05/2026
    ('TCK-034', 16, 3, '2026-01-01 10:22:00', '2026-01-04 12:28:00', 'MOYENNE', 'CLOTURE'), -- Kateb Yacine | 1re enquête CSV 06/01/2026
    ('TCK-035',  6, 1, '2026-01-01 16:30:00', '2026-01-06 13:42:00', 'MOYENNE', 'CLOTURE'), -- Technopole | 1re enquête CSV 11/01/2026
    ('TCK-036', 39, 1, '2026-01-11 16:29:00', '2026-01-12 16:57:00', 'MOYENNE', 'CLOTURE'), -- Direction Régionale Est | 1re enquête CSV 16/01/2026
    ('TCK-037',  1, 1, '2026-01-18 12:20:00', '2026-01-18 13:15:00', 'ELEVEE', 'CLOTURE'), -- Technopole | 1re enquête CSV 21/01/2026
    ('TCK-038', 30, 1, '2026-01-18 10:41:00', '2026-01-21 15:28:00', 'ELEVEE', 'CLOTURE'), -- Get Forward Institute | 1re enquête CSV 26/01/2026
    ('TCK-039', 53, 1, '2026-01-25 09:57:00', '2026-01-26 13:22:00', 'MOYENNE', 'CLOTURE'), -- Bioclinic | 1re enquête CSV 31/01/2026
    ('TCK-040', 43, 2, '2026-01-22 10:27:00', '2026-02-04 09:15:00', 'MOYENNE', 'CLOTURE'), -- Direction Régionale Ouest | 1re enquête CSV 05/02/2026
    ('TCK-041', 38, 2, '2026-02-05 08:35:00', '2026-02-09 13:48:00', 'FAIBLE', 'CLOTURE'), -- Direction Régionale Est | 1re enquête CSV 10/02/2026
    ('TCK-042', 36, 3, '2026-02-05 14:32:00', '2026-02-10 09:55:00', 'MOYENNE', 'CLOTURE'), -- Direction Régionale Est | 1re enquête CSV 15/02/2026
    ('TCK-043', 41, 2, '2026-06-14 11:25:00', NULL, 'MOYENNE', 'EN_COURS'), -- Direction Régionale Ouest | aucune enquête CSV | Remplacement en attente - Direction Régionale Ouest
    ('TCK-044', 25, 1, '2026-02-12 08:55:00', '2026-02-19 16:13:00', 'FAIBLE', 'CLOTURE'), -- Excellence | 1re enquête CSV 25/02/2026
    ('TCK-045', 26, 2, '2026-02-18 10:28:00', '2026-02-23 12:17:00', 'MOYENNE', 'CLOTURE'), -- Get Forward Institute | 1re enquête CSV 02/03/2026
    ('TCK-046', 43, 3, '2026-02-12 08:34:00', '2026-02-26 09:08:00', 'FAIBLE', 'CLOTURE'), -- Direction Régionale Ouest | 1re enquête CSV 07/03/2026
    ('TCK-047', 18, 5, '2026-03-10 15:13:00', '2026-03-11 14:50:00', 'MOYENNE', 'CLOTURE'), -- Kateb Yacine | 1re enquête CSV 12/03/2026
    ('TCK-048', 13, 1, '2026-03-10 08:00:00', '2026-03-15 10:49:00', 'MOYENNE', 'CLOTURE'), -- Kateb Yacine | 1re enquête CSV 17/03/2026
    ('TCK-049', 15, 2, '2026-03-11 09:47:00', '2026-03-15 16:54:00', 'MOYENNE', 'CLOTURE'), -- Kateb Yacine | 1re enquête CSV 22/03/2026
    ('TCK-050', 37, 3, '2026-03-23 15:46:00', '2026-03-26 09:26:00', 'MOYENNE', 'CLOTURE'), -- Direction Régionale Est | 1re enquête CSV 27/03/2026
    ('TCK-051', 42, 3, '2026-03-26 12:00:00', '2026-03-31 12:12:00', 'MOYENNE', 'CLOTURE'), -- Direction Régionale Ouest | 1re enquête CSV 01/04/2026
    ('TCK-052', 45, 1, '2026-03-26 16:21:00', '2026-03-30 15:02:00', 'MOYENNE', 'CLOTURE'), -- Bioclinic | 1re enquête CSV 06/04/2026
    ('TCK-053', 35, 4, '2026-04-05 03:23:00', '2026-04-07 13:49:00', 'ELEVEE', 'CLOTURE'), -- Direction Régionale Est | 1re enquête CSV 11/04/2026
    ('TCK-054', 47, 4, '2026-04-07 06:25:00', '2026-04-07 11:52:00', 'ELEVEE', 'CLOTURE'), -- Bioclinic | 1re enquête CSV 16/04/2026
    ('TCK-055', 36, 3, '2026-04-12 10:18:00', '2026-04-14 11:52:00', 'MOYENNE', 'CLOTURE'), -- Direction Régionale Est | 1re enquête CSV 21/04/2026
    ('TCK-056', 27, 1, '2026-04-14 08:44:00', '2026-04-15 11:39:00', 'ELEVEE', 'CLOTURE'), -- Get Forward Institute | 1re enquête CSV 26/04/2026
    ('TCK-057',  7, 3, '2026-04-14 10:50:00', '2026-04-20 09:07:00', 'MOYENNE', 'CLOTURE'), -- Technopole | 1re enquête CSV 01/05/2026
    ('TCK-058', 45, 3, '2026-04-30 16:13:00', '2026-05-03 12:29:00', 'ELEVEE', 'CLOTURE'), -- Bioclinic | 1re enquête CSV 06/05/2026
    ('TCK-059', 31, 2, '2026-04-30 14:28:00', '2026-05-10 16:52:00', 'MOYENNE', 'CLOTURE'), -- Get Forward Institute | 1re enquête CSV 11/05/2026
    ('TCK-060',  8, 3, '2026-05-03 09:00:00', '2026-05-14 10:08:00', 'FAIBLE', 'CLOTURE'); -- Technopole | 1re enquête CSV 16/05/2026
GO

/* =============================================================================
   6. Contrôles de cohérence
   Chaque contrôle indique ce qu'il vérifie et le résultat attendu
   ============================================================================= */
-- Vérifie que tous les sites ont été insérés (attendu : 7)
SELECT 'nb_sites' AS controle, COUNT(*) AS valeur FROM Site

-- Vérifie que les wilayas d'implantation ont été chargées (attendu : 2)
UNION ALL SELECT 'nb_wilayas', COUNT(*) FROM Wilaya

-- Vérifie que les communes d'implantation ont été chargées (attendu : 4)
UNION ALL SELECT 'nb_communes', COUNT(*) FROM Commune

-- Vérifie que toutes les catégories de panne sont présentes (attendu : 5)
UNION ALL SELECT 'nb_categories', COUNT(*) FROM Categorie_Panne

-- Vérifie que tout le parc d'équipements a été inséré (attendu : 53)
UNION ALL SELECT 'nb_equipements', COUNT(*) FROM Equipement

-- Vérifie que les tickets TCK-001 à TCK-060 ont tous été insérés (attendu : 60)
UNION ALL SELECT 'nb_tickets', COUNT(*) FROM Ticket_Incident

-- Vérifie le nombre de tickets clôturés (attendu : 59)
UNION ALL SELECT 'tickets_clotures', COUNT(*) FROM Ticket_Incident WHERE etat = 'CLOTURE'

-- Vérifie qu'un seul ticket reste en cours, TCK-043 (attendu : 1)
UNION ALL SELECT 'tickets_en_cours', COUNT(*) FROM Ticket_Incident WHERE etat = 'EN_COURS'

-- Vérifie qu'aucun ticket clôturé n'a une date de clôture vide (RG8, RG9) (attendu : 0)
UNION ALL SELECT 'anomalie_cloture_sans_date', COUNT(*) FROM Ticket_Incident WHERE etat = 'CLOTURE' AND date_cloture IS NULL

-- Vérifie qu'aucun ticket non clôturé ne possède une date de clôture (RG8, RG9) (attendu : 0)
UNION ALL SELECT 'anomalie_date_sans_cloture', COUNT(*) FROM Ticket_Incident WHERE etat <> 'CLOTURE' AND date_cloture IS NOT NULL

-- Vérifie qu'aucun ticket n'est clôturé avant sa détection (RG10) (attendu : 0)
UNION ALL SELECT 'anomalie_cloture_avant_detection', COUNT(*) FROM Ticket_Incident WHERE date_cloture < date_detection

-- Vérifie qu'aucune détection ne sort du 1er semestre 2026 (RG6) (attendu : 0)
UNION ALL SELECT 'anomalie_hors_periode', COUNT(*) FROM Ticket_Incident WHERE date_detection < '2026-01-01' OR date_detection >= '2026-07-01'

-- Vérifie que chaque équipement est rattaché à un site existant (attendu : 0)
UNION ALL SELECT 'anomalie_equipement_sans_site', COUNT(*) FROM Equipement e LEFT JOIN Site s ON s.id_site = e.id_site WHERE s.id_site IS NULL

-- Vérifie que chaque ticket porte sur un équipement existant (attendu : 0)
UNION ALL SELECT 'anomalie_ticket_sans_equipement', COUNT(*) FROM Ticket_Incident t LEFT JOIN Equipement e ON e.id_equipement = t.id_equipement WHERE e.id_equipement IS NULL

-- Vérifie que chaque site dispose d'au moins un équipement (attendu : 0)
UNION ALL SELECT 'site_sans_equipement', COUNT(*) FROM Site s WHERE NOT EXISTS (SELECT 1 FROM Equipement e WHERE e.id_site = s.id_site)

-- Vérifie qu'aucune commune n'a été chargée sans site implanté (attendu : 0)
UNION ALL SELECT 'commune_sans_site', COUNT(*) FROM Commune c WHERE NOT EXISTS (SELECT 1 FROM Site s WHERE s.code_commune = c.code_commune)

-- Vérifie qu'aucune wilaya n'a été chargée sans commune (attendu : 0)
UNION ALL SELECT 'wilaya_sans_commune', COUNT(*) FROM Wilaya w WHERE NOT EXISTS (SELECT 1 FROM Commune c WHERE c.code_wilaya = w.code_wilaya)

-- Vérifie que chaque site est situé dans une commune existante (RG1) (attendu : 0)
UNION ALL SELECT 'anomalie_site_sans_commune', COUNT(*) FROM Site s LEFT JOIN Commune c ON c.code_commune = s.code_commune WHERE c.code_commune IS NULL;

-- Vérifie la répartition des tickets entre les sites:
-- (attendu, du site 1 au site 7 : 14, 9, 7, 11, 8, 4, 7)
SELECT s.id_site, s.type_site, s.nom_site, COUNT(*) AS nb_tickets
FROM Ticket_Incident t
JOIN Equipement e ON e.id_equipement = t.id_equipement
JOIN Site s       ON s.id_site = e.id_site
GROUP BY s.id_site, s.type_site, s.nom_site
ORDER BY s.id_site;
GO

PRINT 'Base Incidents_OLTP créée et alimentée : 6 tables.';
GO