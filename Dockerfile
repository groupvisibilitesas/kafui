# syntax=docker/dockerfile:1
###############################################################################
#  Image du client — couche MINCE au-dessus de l'image de base Odoo.
#
#  L'image de base (Odoo + Enterprise issus de vos dépôts privés, wkhtmltopdf,
#  dépendances Python) est construite à part, une fois par version :
#      ./base-images/build.sh 19.0 enterprise --push
#
#  Ici on n'ajoute que ce qui appartient au client : ses dépendances Python,
#  ses modules, sa configuration. Build : ~30 secondes.
###############################################################################
# Image de base par défaut. docker-compose.yml la passe depuis le .env (ou depuis
# les variables de Coolify/Dokploy) : si ODOO_BASE_IMAGE y est défini, c'est
# cette valeur qui l'emporte sur celle ci-dessous.
ARG ODOO_BASE_IMAGE=ghcr.io/groupvisibilitesas/odoo-enterprise:19.0-20261117
FROM ${ODOO_BASE_IMAGE}

USER root

# --- Outils requis par entrypoint.sh et healthcheck.sh -------------------------
# envsubst (gettext-base) génère odoo.conf ; curl sert au healthcheck ;
# pg_isready (postgresql-client) attend la base. Absents de certaines images de
# base -> le conteneur sort en 127 (« command not found ») et redémarre en boucle.
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends gettext-base curl postgresql-client; \
    rm -rf /var/lib/apt/lists/*

# C.UTF-8 est toujours présente : évite « perl: warning: Setting locale failed »
# (pg_isready est un wrapper perl) quand en_US.UTF-8 n'est pas générée.
ENV LANG=C.UTF-8 LC_ALL=C.UTF-8

# --- Dépendances Python spécifiques à ce client ------------------------------
COPY requirements.txt /tmp/requirements.txt
RUN set -eux; \
    if [ -s /tmp/requirements.txt ] && grep -qvE '^\s*(#|$)' /tmp/requirements.txt; then \
        pip install --no-cache-dir --break-system-packages -r /tmp/requirements.txt; \
    else \
        echo "aucune dépendance Python supplémentaire"; \
    fi; \
    rm -f /tmp/requirements.txt

# --- Code du client -----------------------------------------------------------
COPY --chown=odoo:odoo addons-custom /mnt/addons-custom
COPY --chown=odoo:odoo addons-oca    /mnt/addons-oca

# --- Configuration et scripts -------------------------------------------------
COPY config/odoo.conf.tpl   /etc/odoo/odoo.conf.tpl
COPY entrypoint.sh          /usr/local/bin/odoo-entrypoint
COPY scripts/healthcheck.sh /usr/local/bin/odoo-healthcheck

RUN set -eux; \
    chmod +x /usr/local/bin/odoo-entrypoint /usr/local/bin/odoo-healthcheck; \
    mkdir -p /var/lib/odoo /var/log/odoo /etc/odoo; \
    chown -R odoo:odoo /var/lib/odoo /var/log/odoo /etc/odoo /mnt

# Pas de « USER odoo » : l'entrypoint démarre en root pour réparer les droits
# des volumes, puis se relance lui-même en utilisateur odoo (setpriv).

EXPOSE 8069 8072 5678

HEALTHCHECK --interval=30s --timeout=10s --start-period=120s --retries=5 \
    CMD /usr/local/bin/odoo-healthcheck

ENTRYPOINT ["/usr/local/bin/odoo-entrypoint"]
CMD ["odoo"]
