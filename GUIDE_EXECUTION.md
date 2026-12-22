# Guide d'exécution - Projet BI 02 : Gestion des incidents et qualité de résolution

---

## 0. Prérequis

- SQL Server (instance locale) et SQL Server Management Studio (SSMS)
- Visual Studio avec les extensions :
  - **SQL Server Integration Services Projects** (pour les packages SSIS)
  - **Microsoft Analysis Services Projects** (pour le cube SSAS)
- Une instance SQL Server Analysis Services (mode multidimensionnel) pour le cube
- Git
> **Astuce (avant de commencer)** : actuellement, nos gestionnaires de connexion pointent vers `localhost`,l'instance SQL Server **par défaut** (`MSSQLSERVER`). Utilisez-la pour ne pas avoir à les modifier. Sinon, gardez votre instance et suivez l'étape 6.2.

## 1. Récupérer le projet

```bash
git clone https://github.com/noorel22/Projet_BI_2.git
```


## 2. Créer et alimenter la base OLTP (SSMS)

1. Ouvrir SSMS et se connecter à l'instance SQL Server.
2. Ouvrir puis exécuter le script de création et d'alimentation de l'OLTP : 'scripts/implement_alimente_OLTP.sql'
3. **Vérification** : tous les contrôles de cohérence en fin de script doivent passer.

```

## 3. Créer l'ODS (SSMS)

1. Ouvrir puis exécuter le script de création de l'ODS : scripts/implementation_ODS.sql
2. **Vérification** : les tables de l'ODS existent et sont vides à ce stade.

## 4. Mettre en place la traçabilité

Pour conserver les journaux d'exécution de l'ETL, exécuter dans cet ordre :

1. le script de création des tables de logs : scripts/etl_log_setup.sql
2. le script de la procédure de log : scripts/etl_log_procedure.sql


## 5. Créer l'entrepôt de données (SSMS)

Exécuter le script de création du DW : scripts/implementer_DW.sql.

## 6. Phase ETL (Visual Studio)

### 6.1 Ouvrir la solution

1. Ouvrir Visual Studio.
2. Menu **Fichier > Ouvrir > Projet/Solution**.
3. Aller dans le dossier `etl/` du dépôt cloné et sélectionner le fichier `Incident_ETL.slnx`.

### 6.2 Adapter les gestionnaires de connexion

Les packages sont configurés avec une instance nommée **`localhost`**. Si votre instance SQL Server porte un autre nom (par exemple `NOMPC\SQLEXPRESS`), il faut modifier les paramètres :

1. Dans l'**Explorateur de solutions**, ouvrir un package.
2. En bas de la fenêtre, onglet **Gestionnaires de connexions**.
3. Double-cliquer sur chaque gestionnaire de connexion et remplacer le **nom du serveur** par le nom de votre instance.
5. Pour le gestionnaire de connexion du **fichier CSV** appelé 'CM_Enquetes' (ce n'est pas un gestionnaire global , sonc il faut d'abord cliquer sur le package chargement_csv, pour le retouver): indiquer le chemin du fichier des enquêtes de satisfaction sur votre machine : `[chemin_du_dépot_global/enquetes_satisfaction_externes.csv]`.

### 6.3 Exécuter les packages, dans cet ordre


1. **Chargement OLTP** : OLTP vers ODS
2. **Chargement CSV** : fichier des enquêtes de satisfaction vers ODS
3. **Chargement DW** : ODS vers entrepôt de données (dimensions puis tables de faits)

**Vérification après chaque package** : comparer le nombre de lignes de la table source et de la table cible ou vérifier les tables de tracabilité "Run_log" et "Step_log".

```sql
SELECT * FROM etl.Run_Log ;
SELECT * FROM etl.Step_Log ;
SELECT * FROM dbo.ods_Rejet;
SELECT * FROM etl.Correction_Log;
```

### 6.4 Contrôler l'entrepôt

Dans SSMS, exécuter le script 'scripts/verification_DW.sql'. Les contrôles doivent confirmer que les dimensions et les faits sont correctement chargés.

## 7. Cube SSAS

### 7.1 Se connecter à l'instance Analysis Services (SSMS)

1. Dans l'**Explorateur d'objets**, cliquer sur **Se connecter > Analysis Services**.
2. Se connecter à votre instance Analysis Services.

### 7.2 Ouvrir le projet (Visual Studio)

1. Ouvrir Visual Studio, 
2. Menu **Fichier > Ouvrir > Projet/Solution**.
3. Aller dans le dossier `cube/` du dépôt cloné et sélectionner le fichier `Incidents_Cube.slnx`.

### 7.3 Configurer la source de données

1. Dans l'**Explorateur de solutions**, ouvrir *Sources de données* et double-cliquer sur `Incidents_DW.ds`.
2. Onglet **Général** : cliquer sur **Modifier** et indiquer le nom de votre instance **SQL Server (ou vous avez chargé le DWh)**.
3. Onglet **Informations d'emprunt d'identité** : 
   - Choisir **Utiliser un nom d'utilisateur et un mot de passe Windows spécifiques**.
   - Saisir votre compte sous la forme `NOMPC\utilisateur` et son mot de passe Windows.
   - Ce compte doit avoir le droit de lecture sur l'entrepôt.
4. Cliquer sur **OK**.

> Alternative : **Utiliser le compte de service**, uniquement si le compte du service Analysis Services a le droit de lecture sur l'entrepôt. Nous n'avons pas configuré cette permission dans ce projet.

### 7.4 Configurer le serveur de déploiement

1. Clic droit sur le projet **Incidents_Cube** (sous la solution) > **Propriétés**.
2. Ouvrir **Propriétés de configuration > Déploiement**.
3. Dans **Cible > Serveur**, remplacer la valeur existante par le nom de votre instance **Analysis Services** (étape 7.1).
4. Cliquer sur **Appliquer**, puis **OK**.

### 7.5 Déployer

1. Clic droit sur le projet **Incidents_Cube** > **Déployer**.
2. Attendre le message indiquant que le déploiement a réussi. L'option de traitement étant sur **Full**, le cube est aussi traité.
3. Si le cube n'est pas traité : clic droit sur `[Cube_Incidents]` > **Traiter** > **Exécuter**.

### 7.6 Vérifier

Double-cliquer sur `Cube_Incidents.cube` et parcourir les onglets : vous devez y trouver le schéma du cube, les mesures et les KPI.

## 8. Tableau de bord

1. Ouvrir le fichier `dashboard` qui se trouve dans le dépôt.
2. Un message indique que le serveur Analysis Services est introuvable ou incorrect : cliquer sur **Modifier**.
3. Saisir le nom de l'instance **Analysis Services** où le cube a été déployé.
4. Choisir la base `Incidents_Cube` et cliquer sur **OK**.
5. Le tableau de bord s'affiche avec ses **3 pages** ; vous pouvez appliquer les filtres et explorer les données.


## 8. Problèmes fréquents

| Symptôme | Cause probable | Solution |
|---|---|---|
| Erreur de connexion dans un package | Le nom de l'instance n'est pas `localhost` | Modifier les gestionnaires de connexion (étape 6.2) |
| Le package CSV échoue | Mauvais chemin du fichier | Corriger le chemin dans le gestionnaire de connexion du CSV |
| Échec du déploiement du cube | Mauvais serveur Analysis Services | Corriger *Propriétés > Déploiement* (étape 7) |
| Tables vides après un package | Une étape précédente a été sautée | Reprendre l'ordre à partir de l'étape 2 |
