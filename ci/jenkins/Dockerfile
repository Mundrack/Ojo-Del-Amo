# Jenkins local para la CI de El Ojo del Amo (guía: ci/jenkins/README.md).
# Jenkins LTS con Java 21, Node 22 (el de .nvmrc) y solo los plugins necesarios.
FROM node:22-bookworm-slim AS node

FROM jenkins/jenkins:lts-jdk21
USER root
COPY --from=node /usr/local/bin/node /usr/local/bin/node
COPY --from=node /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -sf /usr/local/lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
 && ln -sf /usr/local/lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx \
 && node --version && npm --version
# Raíces extra de esta PC (ci/jenkins/ca/*.crt, fuera de git): si un antivirus
# revisa HTTPS, Java, Node y git confían en lo mismo que ya confía Windows.
COPY ca/ /usr/local/share/ca-certificates/extra/
RUN (command -v update-ca-certificates >/dev/null && update-ca-certificates) || true; \
    for f in /usr/local/share/ca-certificates/extra/*.crt; do \
      [ -e "$f" ] || continue; \
      keytool -importcert -noprompt -cacerts -storepass changeit -alias "extra-$(basename "$f" .crt)" -file "$f"; \
    done
ENV NODE_EXTRA_CA_CERTS=/etc/ssl/certs/ca-certificates.crt
# Aviso de Java del 21-oct-2026 (CVE-2026-91403, eMudhra/emSign): mientras
# jenkins/jenkins:lts-jdk21 traiga un JDK anterior a 21.0.13, Java y el resto
# del contenedor dejan de confiar en las raíces de eMudhra/emSign. Es parcial
# (hay intermediarios con firma cruzada): se quita cuando la imagen traiga el
# JDK corregido. Jenkins solo habla con GitHub, npm y el sitio de plugins.
RUN keytool -list -cacerts -storepass changeit | grep -iE 'emudhra|emsign' \
    | sed -E 's/, [A-Z][a-z]{2} [0-9]{1,2}, [0-9]{4}, trustedCertEntry.*$//' \
    | while IFS= read -r alias; do keytool -delete -noprompt -cacerts -storepass changeit -alias "$alias"; done; \
    rm -f /usr/share/ca-certificates/mozilla/emSign_*.crt /usr/share/ca-certificates/mozilla/eMudhra_*.crt; \
    (command -v update-ca-certificates >/dev/null && update-ca-certificates --fresh >/dev/null) || true
USER jenkins
COPY plugins.txt /usr/share/jenkins/ref/plugins.txt
RUN jenkins-plugin-cli --plugin-file /usr/share/jenkins/ref/plugins.txt
# ALLOW_LOCAL_CHECKOUT: la librería compartida ojo-ci se carga de un repositorio
# git local dentro del contenedor (init.groovy.d/04-libreria.groovy).
ENV JAVA_OPTS="-Djenkins.install.runSetupWizard=false -Dfile.encoding=UTF-8 -Dsun.jnu.encoding=UTF-8 -Dhudson.plugins.git.GitSCM.ALLOW_LOCAL_CHECKOUT=true" \
    LANG=C.UTF-8
