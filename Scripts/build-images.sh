#!/usr/bin/env bash
# Fabrique les images Kolla de ce projet avec kolla-build et les envoie dans
# un registre privé.
#
# NON TESTÉ : écrit d'après la lecture du code de Kolla stable/2026.1 (22.2.0).
# À essayer d'abord avec DRY_RUN=1, puis sur une seule image (ONLY=keystone).
#
# Prérequis : Docker installé, un registre qui répond (Docs/Images.md),
# un environnement virtuel avec "pip install kolla==22.2.0" (voir Docs/Images.md).
#
# Variables :
#   CONF     fichier de configuration (défaut : Config/kolla-build.conf)
#   ONLY     une seule expression (ex. ONLY=keystone) pour un essai
#   PUSH=1   envoie les images au registre (défaut : 0, construction locale)
#   DRY_RUN=1  affiche la liste des images sans rien construire
set -euo pipefail

CONF="${CONF:-$(dirname "$0")/../Config/kolla-build.conf}"
PUSH="${PUSH:-0}"

command -v kolla-build >/dev/null || { echo "ERREUR : kolla-build introuvable (voir Docs/Images.md)." >&2; exit 1; }
command -v docker >/dev/null || { echo "ERREUR : docker introuvable." >&2; exit 1; }
[[ -f "$CONF" ]] || { echo "ERREUR : $CONF introuvable." >&2; exit 1; }

# Une expression régulière par service utilisé (voir Config/globals.yml).
# Kolla construit aussi automatiquement les images "parentes" nécessaires.
REGEX=(
  '^cron$' '^etcd$' '^fluentd$' '^haproxy$' '^keepalived$' '^kolla-toolbox$'
  '^mariadb' '^memcached$' '^openvswitch' '^proxysql$' '^rabbitmq$' '^valkey$'
  '^iscsid$' '^tgtd$'
  '^keystone' '^glance' '^nova-' '^neutron-' '^placement' '^cinder-' '^heat-' '^horizon$'
  '^barbican' '^magnum' '^designate' '^prometheus' '^grafana'
)
[[ -n "${ONLY:-}" ]] && REGEX=("${ONLY}")

ARGS=(--config-file "$CONF")
[[ "$PUSH" == "1" ]] && ARGS+=(--push)

if [[ "${DRY_RUN:-0}" == "1" ]]; then
  kolla-build "${ARGS[@]}" --list-images "${REGEX[@]}"
  exit 0
fi

kolla-build "${ARGS[@]}" "${REGEX[@]}"
echo "Terminé. Résumé : voir ./build-logs et la fin de la sortie ci-dessus."
