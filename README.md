# hello-spring-claude

Application Spring Boot minimale (Java 21, Spring Boot 4.2, Maven) qui expose un seul endpoint :

```
GET /hello
```

Le projet est volontairement simple. Son but est de servir de **support de déploiement sur OpenShift** avec [OpenShift Local (CRC)](https://developers.redhat.com/products/openshift-local/overview), en comparant plusieurs façons de construire et déployer une application :

1. **S2I** (Source-to-Image) depuis le dépôt Git
2. **Containerfile** (build `docker` strategy dans OpenShift, ou build local avec Podman)
3. **`oc new-app` directement depuis une image** déjà publiée sur Quay.io ou Docker Hub

## Structure

```
.
├── Containerfile                 # build multi-stage (UBI 9 + OpenJDK 21)
├── pom.xml                       # produit target/hello-spring-claude.jar
└── src/main/java/com/example/hello
    ├── HelloSpringClaudeApplication.java
    ├── controller/HelloController.java   # GET /hello
    └── service/HelloService.java
```

L'application écoute sur le port **8080**.

## Prérequis

- [CRC](https://developers.redhat.com/products/openshift-local/overview) installé et démarré
- CLI `oc` (fournie par CRC)
- (optionnel) Podman, JDK 21 et Maven pour build et test en local

### Démarrer CRC et se connecter

```bash
crc setup
crc start

# Charge la CLI oc dans le shell
eval $(crc oc-env)

# Affiche l'URL et les identifiants de connexion
crc console --credentials

oc login -u developer https://api.crc.testing:6443
oc new-project hello
```

## Test en local

```bash
./mvnw spring-boot:run
curl http://localhost:8080/hello
```

Ou via le conteneur :

```bash
podman build -t hello-spring-claude -f Containerfile .
podman run --rm -p 8080:8080 hello-spring-claude
curl http://localhost:8080/hello
```

## Option 1 : S2I (Source-to-Image)

OpenShift compile le code source avec une image builder Java, sans aucun Containerfile.

```bash
# Vérifier les tags disponibles de l'image builder Java
oc get is java -n openshift -o jsonpath='{.spec.tags[*].name}'

# Build + déploiement depuis Git (remplacer l'URL du dépôt)
oc new-app java:openjdk-21-ubi9~https://github.com/<utilisateur>/hello-spring-claude.git \
  --name=hello-spring-claude

# Suivre le build
oc logs -f bc/hello-spring-claude
```

On peut aussi envoyer le répertoire local sans passer par Git :

```bash
oc new-app java:openjdk-21-ubi9 --name=hello-spring-claude --binary
oc start-build hello-spring-claude --from-dir=. --follow
```

> Si le tag `openjdk-21-ubi9` n'existe pas dans votre version d'OpenShift, utiliser le tag Java 21 listé par la commande ci-dessus.

## Option 2 : Containerfile

Le `Containerfile` fait un build multi-stage : compilation Maven avec `ubi9/openjdk-21`, puis exécution du jar avec `ubi9/openjdk-21-runtime`.

Avec la stratégie `docker`, OpenShift construit l'image directement depuis le dépôt Git. Par contre, il cherche un fichier nommé `Dockerfile` par défaut et ne détecte pas `Containerfile` : il faut renseigner `dockerfilePath` sur le `BuildConfig`.

```bash
# BuildConfig en stratégie docker, source = dépôt Git (remplacer l'URL)
oc new-build https://github.com/<utilisateur>/hello-spring-claude.git \
  --name=hello-spring-claude --strategy=docker

# Pointer vers le Containerfile
oc patch bc/hello-spring-claude --type=merge \
  -p '{"spec":{"strategy":{"dockerStrategy":{"dockerfilePath":"Containerfile"}}}}'

# Lancer le build
oc start-build hello-spring-claude --follow

# Déployer l'image produite
oc new-app --image-stream=hello-spring-claude --name=hello-spring-claude
```

Variante sans Git : créer le `BuildConfig` avec `--binary` à la place de l'URL, puis lancer le build avec `oc start-build hello-spring-claude --from-dir=. --follow`.

> Cette variante Git n'a pas été testée sur CRC. Si `oc new-build` se plaint de ne pas trouver de `Dockerfile` pendant la détection, créer d'abord le `BuildConfig` en mode `--binary`, appliquer le `patch`, puis ajouter la source Git.

Variante : construire en local avec Podman, puis pousser vers le registre interne de CRC (voir aussi l'option 3 pour un registre externe).

## Option 3 : `oc new-app` depuis Quay.io ou Docker Hub

Ici aucun build n'a lieu dans OpenShift : on déploie une image déjà publiée.

### Construire et publier l'image

```bash
# Quay.io
podman build -t quay.io/<utilisateur>/hello-spring-claude:latest -f Containerfile .
podman login quay.io
podman push quay.io/<utilisateur>/hello-spring-claude:latest

# Docker Hub
podman build -t docker.io/<utilisateur>/hello-spring-claude:latest -f Containerfile .
podman login docker.io
podman push docker.io/<utilisateur>/hello-spring-claude:latest
```

Le dépôt doit être **public**, sinon créer un secret de pull (voir plus bas).

### Déployer

```bash
# Depuis Quay.io
oc new-app --name=hello-spring-claude \
  --image=quay.io/<utilisateur>/hello-spring-claude:latest

# Depuis Docker Hub
oc new-app --name=hello-spring-claude \
  --image=docker.io/<utilisateur>/hello-spring-claude:latest
```

#### Dépôt privé

```bash
oc create secret docker-registry regcred \
  --docker-server=quay.io \
  --docker-username=<utilisateur> \
  --docker-password=<mot-de-passe-ou-token>

oc secrets link default regcred --for=pull
```

## Exposer et tester l'application

Quelle que soit l'option choisie :

```bash
# Crée une route (le service écoute sur 8080)
oc expose svc/hello-spring-claude

# Récupérer l'URL
oc get route hello-spring-claude -o jsonpath='{.spec.host}{"\n"}'

curl http://$(oc get route hello-spring-claude -o jsonpath='{.spec.host}')/hello
```

## Commandes utiles

```bash
oc get pods
oc logs -f deployment/hello-spring-claude
oc status
oc delete all -l app=hello-spring-claude   # nettoyer
oc delete project hello                    # tout supprimer
```

## Dépannage

| Symptôme | Piste |
|---|---|
| `ImagePullBackOff` | Image ou tag incorrect, ou dépôt privé sans secret de pull |
| Le build Containerfile ne trouve pas de Dockerfile | `dockerfilePath` non défini sur le `BuildConfig` (voir option 2) |
| `oc new-app` ne trouve pas `java:openjdk-21-ubi9` | Vérifier `oc get is java -n openshift` |
| Route inaccessible | Vérifier `oc get svc` (port 8080) et `oc get route` |
| CRC manque de mémoire | `crc config set memory 16384` puis `crc stop && crc start` |
