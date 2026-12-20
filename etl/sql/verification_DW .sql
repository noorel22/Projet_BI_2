/* =============================================================================
   verification_DW.sql : requêtes de contrôle du chargement de Incidents_DW
   -----------------------------------------------------------------------------
   À exécuter APRÈS le package chargement_DW.dtsx (SSMS, une requête à la fois :
   sélectionner la requête puis F5).
   Le rapport ne cite que le numéro de la requête et le résultat attendu.

   Les valeurs « attendues » correspondent aux données actuelles de Incidents_OLTP
   (53 équipements, 60 tickets, 59 clôturés, 1 en cours, 96 enquêtes valides).
   Les requêtes qui comparent le DW à l'ODS (03, 05, 07, 08, 09) lisent aussi la
   base Incidents_ODS : elle doit se trouver sur le même serveur.

   01  Nombre de lignes de chaque table du DW
   02  Fait_Satisfaction jointe à ses dimensions
   03  Dimensions Équipement, Gravité, État et Fait_Incident : DW comparé à l'ODS
   04  Fait_Incident jointe à ses dimensions (dont la date de clôture)
   05  Tickets non clôturés : délais NULL du DW comparés à l'ODS
   06  Contenu de Dim_Gravite et Dim_Etat (valeurs, identifiants, effectifs)
   07  Dim_Temps : couverture des dates de l'ODS, sans date NULL
   08  Absence de doublons et de ticket oublié dans Fait_Incident
   09  Délai de résolution : recalcul à partir de l'ODS
   10  Répartition des incidents par site
   ============================================================================= */

USE Incidents_DW;
GO

/* -----------------------------------------------------------------------------
   Requête 01 : Vérifier le nombre de lignes chargées
   Attendu : aucune table à 0 ; Dim_Equipement = 53 ; Dim_Gravite = 3 ;
             Dim_Etat = 2 ; Fait_Satisfaction = 96 ; Fait_Incident = 60
   ----------------------------------------------------------------------------- */
SELECT 'Dim_Temps' AS Table_Nom, COUNT(*) AS Nombre_Lignes
FROM dbo.Dim_Temps

UNION ALL

SELECT 'Dim_Site', COUNT(*)
FROM dbo.Dim_Site

UNION ALL

SELECT 'Dim_Categorie', COUNT(*)
FROM dbo.Dim_Categorie

UNION ALL

SELECT 'Dim_Etat', COUNT(*)
FROM dbo.Dim_Etat

UNION ALL

SELECT 'Dim_Gravite', COUNT(*)
FROM dbo.Dim_Gravite

UNION ALL

SELECT 'Dim_Equipement', COUNT(*)
FROM dbo.Dim_Equipement

UNION ALL

SELECT 'Fait_Satisfaction', COUNT(*)
FROM dbo.Fait_Satisfaction

UNION ALL

SELECT 'Fait_Incident', COUNT(*)
FROM dbo.Fait_Incident;
GO

/* -----------------------------------------------------------------------------
   Requête 02 : Vérifier la correspondance entre Fait_Satisfaction et ses dimensions
   Attendu : 96 lignes (une par enquête valide), aucune valeur NULL dans
             date_complete, nom_site et nom_categorie
   ----------------------------------------------------------------------------- */
SELECT
    F.Ref_Enquete,
    F.ref_ticket,
    T.date_complete,
    S.nom_site,
    C.nom_categorie,
    F.note_satisfaction,
    F.nombre_enquete,
    F.delai_rappel_min
FROM dbo.Fait_Satisfaction F
INNER JOIN dbo.Dim_Temps T
    ON F.id_date = T.id_date
INNER JOIN dbo.Dim_Site S
    ON F.id_site = S.id_site
INNER JOIN dbo.Dim_Categorie C
    ON F.id_categorie = C.id_categorie;
GO

/* -----------------------------------------------------------------------------
   Requête 03 : Comparer Dim_Equipement, Dim_Gravite, Dim_Etat et Fait_Incident
                avec leurs sources de l'ODS
   Attendu : nb_DW = nb_ODS sur chaque ligne
             (53 équipements, 3 gravités, 2 états, 60 tickets)
   Remarque : Dim_Gravite et Dim_Etat sont chargées par SELECT DISTINCT : elles
              ne contiennent que les valeurs présentes dans les tickets
              (aucun ticket OUVERT : Dim_Etat n'a que CLOTURE et EN_COURS).
   ----------------------------------------------------------------------------- */
SELECT 'Dim_Equipement' AS table_dw,
       (SELECT COUNT(*) FROM Incidents_DW.dbo.Dim_Equipement)              AS nb_DW,
       (SELECT COUNT(*) FROM Incidents_ODS.dbo.ods_Equipement)             AS nb_ODS
UNION ALL
SELECT 'Dim_Gravite',
       (SELECT COUNT(*) FROM Incidents_DW.dbo.Dim_Gravite),
       (SELECT COUNT(DISTINCT gravite) FROM Incidents_ODS.dbo.ods_Ticket_Incident)
UNION ALL
SELECT 'Dim_Etat',
       (SELECT COUNT(*) FROM Incidents_DW.dbo.Dim_Etat),
       (SELECT COUNT(DISTINCT etat) FROM Incidents_ODS.dbo.ods_Ticket_Incident)
UNION ALL
SELECT 'Fait_Incident',
       (SELECT COUNT(*) FROM Incidents_DW.dbo.Fait_Incident),
       (SELECT COUNT(*) FROM Incidents_ODS.dbo.ods_Ticket_Incident);
GO

/* -----------------------------------------------------------------------------
   Requête 04 : Vérifier la correspondance entre Fait_Incident et ses dimensions
   Les dimensions obligatoires sont jointes en INNER JOIN. La date de clôture
   (id_date_cloture peut être NULL) est jointe en LEFT JOIN : un INNER JOIN
   ferait disparaître le ticket non clôturé.
   Attendu : nb_faits_joints = 60 (un par ticket)
             nb_avec_date_cloture = 59
             nb_sans_date_cloture = 1 (TCK-043, en cours)
   ----------------------------------------------------------------------------- */
SELECT
    COUNT(*)                  AS nb_faits_joints,
    COUNT(c.id_date)          AS nb_avec_date_cloture,
    COUNT(*) - COUNT(c.id_date) AS nb_sans_date_cloture
FROM dbo.Fait_Incident f
INNER JOIN dbo.Dim_Temps d       ON d.id_date       = f.id_date_detection
LEFT  JOIN dbo.Dim_Temps c       ON c.id_date       = f.id_date_cloture
INNER JOIN dbo.Dim_Site s        ON s.id_site       = f.id_site
INNER JOIN dbo.Dim_Categorie cat ON cat.id_categorie = f.id_categorie
INNER JOIN dbo.Dim_Equipement e  ON e.id_equipement = f.id_equipement
INNER JOIN dbo.Dim_Gravite g     ON g.id_gravite    = f.id_gravite
INNER JOIN dbo.Dim_Etat t        ON t.id_etat       = f.id_etat;
GO

/* -----------------------------------------------------------------------------
   Requête 05 : Vérifier le traitement des tickets non clôturés
   Attendu : non_clotures_ODS = delai_null_DW = id_date_cloture_null_DW = 1
   ----------------------------------------------------------------------------- */
SELECT
    (SELECT COUNT(*) FROM Incidents_ODS.dbo.ods_Ticket_Incident
      WHERE date_cloture IS NULL)                                  AS non_clotures_ODS,
    (SELECT COUNT(*) FROM Incidents_DW.dbo.Fait_Incident
      WHERE delai_resolution_min IS NULL)                          AS delai_null_DW,
    (SELECT COUNT(*) FROM Incidents_DW.dbo.Fait_Incident
      WHERE id_date_cloture IS NULL)                               AS id_date_cloture_null_DW;
GO

/* -----------------------------------------------------------------------------
   Requête 06 : Contenu de Dim_Gravite et Dim_Etat avec le nombre d'incidents
   À lire avant de construire le cube : les identifiants viennent d'un
   SELECT DISTINCT sans ORDER BY, leur ordre n'est donc pas garanti.
   Attendu (effectifs) : MOYENNE 34, ELEVEE 15, FAIBLE 11 ; CLOTURE 59, EN_COURS 1
   ----------------------------------------------------------------------------- */
SELECT 'Gravite' AS dimension, g.id_gravite AS identifiant,
       g.libelle_gravite AS libelle, COUNT(f.ref_ticket) AS nb_incidents
FROM dbo.Dim_Gravite g
LEFT JOIN dbo.Fait_Incident f ON f.id_gravite = g.id_gravite
GROUP BY g.id_gravite, g.libelle_gravite

UNION ALL

SELECT 'Etat', e.id_etat, e.libelle_etat, COUNT(f.ref_ticket)
FROM dbo.Dim_Etat e
LEFT JOIN dbo.Fait_Incident f ON f.id_etat = e.id_etat
GROUP BY e.id_etat, e.libelle_etat
ORDER BY dimension, identifiant;
GO

/* -----------------------------------------------------------------------------
   Requête 07 : Vérifier Dim_Temps
   La requête source utilise UNION (doublons éliminés) et exclut les dates de
   clôture NULL : id_date est NOT NULL, une ligne NULL ferait échouer l'insertion.
   Attendu : nb_dates_DW = nb_dates_distinctes_ODS ;
             nb_dates_incoherentes = 0 (id_date = AAAAMMJJ de date_complete)
   ----------------------------------------------------------------------------- */
SELECT
    (SELECT COUNT(*) FROM Incidents_DW.dbo.Dim_Temps)                 AS nb_dates_DW,
    (SELECT COUNT(*) FROM (
         SELECT CAST(date_detection AS DATE) AS d
         FROM Incidents_ODS.dbo.ods_Ticket_Incident
         UNION
         SELECT CAST(date_cloture AS DATE)
         FROM Incidents_ODS.dbo.ods_Ticket_Incident
         WHERE date_cloture IS NOT NULL
         UNION
         SELECT Date_Enquete FROM Incidents_ODS.dbo.ods_Enquete
     ) AS x)                                                          AS nb_dates_distinctes_ODS,
    (SELECT COUNT(*) FROM Incidents_DW.dbo.Dim_Temps
      WHERE id_date <> CONVERT(INT, CONVERT(CHAR(8), date_complete, 112))
         OR mois_key <> annee * 100 + num_mois)                       AS nb_dates_incoherentes;
GO

/* -----------------------------------------------------------------------------
   Requête 08 : Absence de doublons et de ticket oublié dans Fait_Incident
   Attendu : nb_doublons = 0 ; nb_tickets_absents_du_fait = 0
   ----------------------------------------------------------------------------- */
SELECT
    (SELECT COUNT(*) FROM (
         SELECT ref_ticket FROM Incidents_DW.dbo.Fait_Incident
         GROUP BY ref_ticket HAVING COUNT(*) > 1) AS d)               AS nb_doublons,
    (SELECT COUNT(*) FROM Incidents_ODS.dbo.ods_Ticket_Incident t
      WHERE NOT EXISTS (SELECT 1 FROM Incidents_DW.dbo.Fait_Incident f
                        WHERE f.ref_ticket = t.ref_ticket))           AS nb_tickets_absents_du_fait;
GO

/* -----------------------------------------------------------------------------
   Requête 09 : Vérifier le délai de résolution (en minutes)
   Recalcule le délai à partir des dates de l'ODS et le compare à la mesure du fait.
   Attendu : nb_ecarts_delai = 0 ;
             somme_delai_min = 370192 et delai_moyen_min = 6274,44
             (59 tickets clôturés, données actuelles)
   ----------------------------------------------------------------------------- */
SELECT
    SUM(CASE WHEN ISNULL(f.delai_resolution_min, -1)
                  <> ISNULL(DATEDIFF(MINUTE, t.date_detection, t.date_cloture), -1)
             THEN 1 ELSE 0 END)                                       AS nb_ecarts_delai,
    SUM(f.delai_resolution_min)                                       AS somme_delai_min,
    CAST(AVG(CAST(f.delai_resolution_min AS FLOAT)) AS DECIMAL(10,2)) AS delai_moyen_min
FROM Incidents_DW.dbo.Fait_Incident f
INNER JOIN Incidents_ODS.dbo.ods_Ticket_Incident t
        ON t.ref_ticket = f.ref_ticket;
GO

/* -----------------------------------------------------------------------------
   Requête 10 : Répartition des incidents par site
   Attendu, du site 1 au site 7 : 14, 9, 7, 11, 8, 4, 7 (total 60)
   ----------------------------------------------------------------------------- */
SELECT s.id_site_source, s.nom_site, COUNT(*) AS nb_incidents
FROM dbo.Fait_Incident f
INNER JOIN dbo.Dim_Site s ON s.id_site = f.id_site
GROUP BY s.id_site_source, s.nom_site
ORDER BY s.id_site_source;
GO

/* -----------------------------------------------------------------------------
   Requête 11 : Vérifier le nombre de ligne dans l'ODS et les table Fait_Satisfaction et ses dimensions
   Attendu : le nombre de lignes est identique pour table.
   ----------------------------------------------------------------------------- */

SELECT 'Dim_Temps' AS Table_DW,
       (SELECT COUNT(*) FROM Incidents_DW.dbo.Dim_Temps) AS Nombre_DW,
       (SELECT COUNT(*)
        FROM (
            SELECT CAST(date_detection AS DATE) AS date_source
            FROM Incidents_ODS.dbo.ods_Ticket_Incident

            UNION

            SELECT CAST(date_cloture AS DATE)
            FROM Incidents_ODS.dbo.ods_Ticket_Incident
            WHERE date_cloture IS NOT NULL

            UNION

            SELECT CAST(Date_Enquete AS DATE)
            FROM Incidents_ODS.dbo.ods_Enquete
        ) AS Dates_Sources) AS Nombre_ODS

UNION ALL

SELECT 'Dim_Site',
       (SELECT COUNT(*) FROM Incidents_DW.dbo.Dim_Site),
       (SELECT COUNT(*) FROM Incidents_ODS.dbo.ods_Site)

UNION ALL

SELECT 'Dim_Etat',
       (SELECT COUNT(*) FROM Incidents_DW.dbo.Dim_Etat),
       (SELECT COUNT(DISTINCT etat)
        FROM Incidents_ODS.dbo.ods_Ticket_Incident
        WHERE etat IS NOT NULL)

UNION ALL

SELECT 'Fait_Satisfaction',
       (SELECT COUNT(*) FROM Incidents_DW.dbo.Fait_Satisfaction),
       (SELECT COUNT(*) FROM Incidents_ODS.dbo.ods_Enquete);