/* =============================================================================
   JOURNAL ETL  (à exécuter APRÈS ETL_Log_Setup.sql, dans SSMS)

  Chaque tâche « Exécuter une instruction SQL » contient une seule ligne de texte :

     1re tâche du package        EXEC etl.usp_Auto_Start 'Nom_Package'
     à la fin des Data Flow     EXEC etl.usp_Auto_Log 'NOM_ETAPE', 'schema.table_source', 'schema.table_cible'
                                    (NULL s'il n'y a pas de table source, par exemple le fichier CSV)
     dernière tâche              EXEC etl.usp_Auto_End


   Comment ça marche : les procédures comptent elles-mêmes les lignes des tables,
   donc SSIS n'a aucun nombre à transporter.
   ============================================================================= */
USE Incidents_ODS;
GO

/* ---------------------------------------------------------------------------
   1. Fonction : donne le run_id du run en cours
   --------------------------------------------------------------------------- */
-- On supprime d'abord la contrainte de ods_Rejet.run_id (créée plus bas),
-- car elle dépend de la fonction. Sans ça, on ne pourrait pas relancer ce script.
IF EXISTS (SELECT 1 FROM sys.default_constraints WHERE name = 'DF_Rejet_Run')
    ALTER TABLE dbo.ods_Rejet DROP CONSTRAINT DF_Rejet_Run;
GO


-- Cette fonction cherche dans Run_Log le run dont le statut est EN_COURS et renvoie son id.
-- MAX : s'il y avait plusieurs runs ouverts, on prend le plus récent.
CREATE OR ALTER FUNCTION etl.fn_Current_Run()
RETURNS INT
AS
BEGIN
    RETURN (SELECT MAX(run_id) FROM etl.Run_Log WHERE status = 'EN_COURS');
END;
GO

/* ---------------------------------------------------------------------------
   2. Valeur par défaut de ods_Rejet.run_id
   --------------------------------------------------------------------------- */
-- Ici, chaque ligne rejetée reçoit automatiquement le numéro du run en cours,
-- grâce à la fonction etl.fn_Current_Run() et on n'a rien à mapper dans SSIS.
IF NOT EXISTS (SELECT 1 FROM sys.default_constraints WHERE name = 'DF_Rejet_Run')
    ALTER TABLE dbo.ods_Rejet ADD CONSTRAINT DF_Rejet_Run DEFAULT (etl.fn_Current_Run()) FOR run_id;
GO


/* ---------------------------------------------------------------------------
   3. usp_Auto_Start : première tâche du package, ouvre un run
   --------------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE etl.usp_Auto_Start
    @package_name VARCHAR(60) = NULL      -- facultatif
AS
BEGIN
    SET NOCOUNT ON;
    -- Si un ancien run est resté EN_COURS, on change son état en ERREUR.
    -- On n'accepte pas deux runs ouverts en même temps, pour que fn_Current_Run() renvoie toujours le bon.
    UPDATE etl.Run_Log SET end_time = SYSDATETIME(), status = 'ERREUR' WHERE status = 'EN_COURS';
    -- On crée la ligne du nouveau run (statut en cours, avec timestamp et le nom de package en cours d'exécution).
    INSERT INTO etl.Run_Log (package_name, start_time, status) VALUES (@package_name, SYSDATETIME(), 'EN_COURS');
END;
GO

/* ---------------------------------------------------------------------------
   4. usp_Auto_Log : pour chaque étape, compte les lignes et écrit dans Step_Log
   --------------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE etl.usp_Auto_Log
    @step_name     VARCHAR(60),            
    @source_table  VARCHAR(128) = NULL,     
    @target_table  VARCHAR(128) = NULL   
AS
BEGIN
    SET NOCOUNT ON;

    /* -------------- Variables locales  -------------- */
    -- @run_id : on récupère le run en cours grâce à la fonction fn_Current_Run().
    DECLARE @run_id INT = etl.fn_Current_Run();
    -- Les compteurs commencent à NULL : s'ils restent NULL, la colonne correspondante
    -- de Step_Log restera vide (compteur non pertinent pour cette étape).
    DECLARE @read INT = NULL, @loaded INT = NULL, @corrected INT = NULL, @rej INT = NULL, @qua INT = NULL;
    -- @sql : texte de la requête à exécuter.
    DECLARE @sql NVARCHAR(1000);

    /* ----- A. Compter les lignes de la table SOURCE ----- */
    IF @source_table IS NOT NULL AND OBJECT_ID(@source_table) IS NOT NULL
    BEGIN

        --on ne peut pas référencer une table comme une variable dans T-SQL
        --donc on construit la requête sous forme de texte (SQL dynamique), puis on l'exécute.
        SET @sql = N'SELECT @n = COUNT(*) FROM ' + @source_table;
        -- sp_executesql exécute le texte @sql. Le paramètre @n est déclaré OUTPUT :
        -- c'est le moyen de récupérer le résultat du COUNT dans notre variable @read.
        EXEC sp_executesql @sql, N'@n INT OUTPUT', @n = @read OUTPUT;

        -- Partie spéciale pour l'étape de nettoyage : on compte aussi les corrections,
        -- les rejets et les quarantaines.
        IF @step_name = 'S3_NETTOYAGE_CSV'
        BEGIN
            -- Lignes réellement corrigées DANS CE RUN, d'après etl.Correction_Log
            --(rempli par le script de nettoyage).
            SELECT @corrected = COUNT(DISTINCT ref_enquete) FROM etl.Correction_Log WHERE run_id = @run_id;

            -- Lignes rejetées / mises en quarantaine dans ce run : elles sont dans ods_Rejet
            SELECT @rej = COUNT(*) FROM dbo.ods_Rejet WHERE run_id = @run_id AND action = 'REJET';
            SELECT @qua = COUNT(*) FROM dbo.ods_Rejet WHERE run_id = @run_id AND action = 'QUARANTAINE';
        END
    END

    /* ----- B. Compter les lignes de la table CIBLE ----- */
    -- Même principe que pour la source : on construit la requête en texte, puis on l'exécute.
    IF @target_table IS NOT NULL
    BEGIN
        SET @sql = N'SELECT @n = COUNT(*) FROM ' + @target_table;
        EXEC sp_executesql @sql, N'@n INT OUTPUT', @n = @loaded OUTPUT;
    END

    /* ----- C. Écrire la ligne dans etl.Step_Log ----- */
    -- On passe tous les compteurs à usp_Log_Step (défini dans ETL_Log_Setup.sql), qui fait l'INSERT.
    EXEC etl.usp_Log_Step @run_id, @step_name, @source_table, @target_table,
                          @read, @loaded, @corrected, @rej, @qua;
END;
GO

/* ---------------------------------------------------------------------------
   5. usp_Auto_End : dernière tâche du package, ferme le run
   --------------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE etl.usp_Auto_End
    @status VARCHAR(10) = 'SUCCES'   -- par défaut SUCCES
AS
BEGIN
    SET NOCOUNT ON;
    -- Si nous sommes arrivés à ce stade (à la fin du package), le package a sûrement réussi :
    -- on change donc le statut du run en SUCCES et on enregistre le timestamp de fin, seulement pour ce run EN COURS.
    UPDATE etl.Run_Log SET end_time = SYSDATETIME(), status = @status WHERE status = 'EN_COURS';
END;
GO