# Images de base épinglées par version ET par digest (sha256), jamais `latest`: un tag peut être
# déplacé par son auteur, un digest est immuable (builds reproductibles, sécurité de la chaîne
# d'approvisionnement). La version exacte est notée en commentaire au-dessus de chaque FROM.
# Les digests sont ceux des listes de manifestes multi-architectures, relevés le 18/11/2026.
# Paquets Alpine épinglés à la mineure (`=~2.11`, hadolint DL3018) : les correctifs de sécurité restent pris, un
# changement de mineure casse le build et se décide. Le dépôt Alpine ne garde pas les anciennes révisions :
# épingler la version exacte (`-rN`) casserait le build à chaque correctif.
# Compilation et assemblage sont séparés. `front-build` et `back-build` compilent : les jobs de tests de la CI les
# construisent, y jouent les tests et en extraient le produit (scripts/qualite/ci_test.sh). `front-dist` et `back-dist` ne
# contiennent que ce produit, et les images le lisent chez elles. À la main, il vient de l'étape de compilation. En
# CI, `docker build --build-context front-dist=<dossier>` remplace l'étape par l'artefact du job de tests :
# BuildKit saute alors la compilation, et l'image contient le produit testé (scripts/release/build_images.sh).
# `USER 10001` (numérique, hadolint DL3066) : Kubernetes (`runAsNonRoot`) ne peut pas vérifier un nom.

# Node 24.22.3 (LTS, fin de support 30/04/2028), Debian 12. Remplace `node` (latest).
FROM node:24-slim@sha256:dc26ae92c9fb15cf6b1d63e20f0944b2efe0f115b20e00be48fb23fceb061c54 AS front-build

COPY ./front /src

WORKDIR /src

# `--ignore-scripts`: n'exécute pas les scripts d'installation des dépendances (vecteur d'attaque de
# la chaîne d'approvisionnement, Sonar S6505). `npm run build` lance `ng build` avec l'Angular CLI du
# package-lock.json au lieu de `npx @angular/cli` qui peut télécharger un paquet à la volée (S6505, S8543).
RUN npm ci --ignore-scripts \
    && npm run build -- --optimization

# Le front compilé, et lui seul. `scratch` : image vide, rien d'autre à fournir quand un artefact la remplace.
FROM scratch AS front-dist

COPY --from=front-build /src/dist/microcrm/browser /

# Gradle 9.9.2 (celui du wrapper) avec JDK 21 (LTS, celui de build.gradle et de l'image d'exécution).
# `./gradlew` télécharge sa propre distribution: l'image apporte surtout le JDK.
FROM gradle:9.9.2-jdk21@sha256:f8c4f7de6ec4f367cbf7fc46db08129ea6a6e9487995bb705c61fbc20f3bc545 AS back-build

COPY ./back /src

WORKDIR /src

# `bootJar` et non `build` : le JAR seul. Les tests, Checkstyle et SpotBugs sont exécutés par le job `test-back` de la
# CI, à partir de cette étape ; les lancer ici empêcherait de construire une image à la main après un écart.
RUN ./gradlew bootJar

# Le JAR, et lui seul (cf. `front-dist`).
FROM scratch AS back-dist

COPY --from=back-build /src/build/libs/microcrm-0.0.1-SNAPSHOT.jar /

# Alpine 3.24.4 (LTS, fin de support 01/06/2028).
FROM alpine:3.24@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf AS front

COPY --from=front-dist / /app/front
COPY misc/docker/Caddyfile /app/Caddyfile

# Utilisateur non privilégié (Sonar S6471), uid fixe pour que les stages soient cohérents.
# Aucune capacité Linux sur le binaire de Caddy: Docker (20.10 et suivants) laisse un processus non root ouvrir
# les ports 80 et 443 dans un conteneur, et Kubernetes l'utilise sur le port 8080. Les ports et les commandes
# `docker run` du README restent inchangés (sauf avec `--network host`, où les ports < 1024 sont refusés).
# Le répertoire personnel (`/home/app`)
# reçoit les données de Caddy (autorité de certification interne). Ses deux dossiers sont créés ici avec le bon
# propriétaire : un volume neuf monté dessus (Compose) en hérite, sinon il appartiendrait à root.
# `--upgrade libcrypto3 libssl3` : même raison que pour le back (OpenSSL 3.5.9-r0 de l'image de base du 01/12/2026).
# `zlib=~1.4` : CVE-2026-4738 (moyenne), zlib 1.3.2-r1 de l'image de base, corrigée en 1.4-r0 (Trivy, 02/12/2026).
# À retirer, comme OpenSSL, quand l'image de base sera reconstruite.
# `busybox`, `busybox-binsh` et `ssl_client` : CVE-2026-140044 (haute), BusyBox 1.37.0-r31 de l'image de base, corrigée en
# r32 (Trivy, 02/12/2026). À retirer, comme OpenSSL et zlib, quand l'image de base sera reconstruite.
RUN apk add --no-cache --upgrade 'libcrypto3=~3.5' 'libssl3=~3.5' 'zlib=~1.4' 'busybox=~1.37' 'busybox-binsh=~1.37' 'ssl_client=~1.37' 'caddy=~2.11' \
    && adduser -D -u 10001 app \
    && install -d -o 10001 -g 10001 /home/app/.local/share/caddy /home/app/.config/caddy

WORKDIR /app

EXPOSE 80
EXPOSE 443

USER 10001

CMD ["/usr/sbin/caddy", "run"]

# Alpine 3.24.4, cf. ci-dessus.
FROM alpine:3.24@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf AS back

COPY --from=back-dist /microcrm-0.0.1-SNAPSHOT.jar /app/back/microcrm-0.0.1-SNAPSHOT.jar

# `--upgrade libcrypto3 libssl3` : l'image de base du 01/12/2026 embarque OpenSSL 3.5.9-r0, visé par deux
# vulnérabilités hautes corrigées dans les dépôts d'Alpine (Trivy, job `scan`). À retirer quand l'étiquette 3.24 sera
# reconstruite et son empreinte mise à jour ci-dessus.
# BusyBox: même raison que pour le front (CVE-2026-140044).
RUN apk add --no-cache --upgrade 'libcrypto3=~3.5' 'libssl3=~3.5' 'busybox=~1.37' 'busybox-binsh=~1.37' 'ssl_client=~1.37' 'openjdk21-jre-headless=~21' \
    && adduser -D -u 10001 app \
    && install -d -o 10001 -g 10001 /data

WORKDIR /app

EXPOSE 8080

# Journaux en JSON au format ECS (lisibles par ELK), adresses électroniques masquées (EmailMaskingLogCustomizer).
# Réglé dans l'image pour valoir partout (Compose, Helm, `docker run`) : en texte simple, rien n'est masqué. La
# bannière de démarrage, qui n'est pas du JSON, est coupée.
ENV LOGGING_STRUCTURED_FORMAT_CONSOLE=ecs \
    SPRING_MAIN_BANNER_MODE=off

# `/data`: emplacement des données quand la base HSQLDB est configurée sur fichier (`run_back.sh --data`,
# une installation sans base séparée). Par défaut la base reste en mémoire. Staging et production utilisent PostgreSQL, hors de l'image.
USER 10001

CMD ["java", "-jar", "/app/back/microcrm-0.0.1-SNAPSHOT.jar"]
