# shellcheck shell=bash
# Fonctions communes à backup.sh et restore.sh: accès aux données (volume HSQLDB, ou base PostgreSQL séparée) pendant
# que le back est arrêté (volume) ou en marche (pg_dump).
# Attend les variables `namespace` et `release`, et définit `volume_pod`. À inclure avec `.`, pas à exécuter.
# shellcheck disable=SC2154 # `namespace` et `release` viennent du script appelant

volume_pod=""

has_data_volume() {
  kubectl -n "$namespace" get persistentvolumeclaim "$release-data" >/dev/null 2>&1
}

# Arrête le back, démarre un pod qui monte son volume (nom dans `volume_pod`), et programme la remise en route à
# la sortie du script, réussie ou non.
with_volume_pod() {
  local replicas image
  replicas=$(kubectl -n "$namespace" get deployment "$release-back" -o jsonpath='{.spec.replicas}')
  image=$(kubectl -n "$namespace" get deployment "$release-back" -o jsonpath='{.spec.template.spec.containers[0].image}')
  volume_pod="$release-volume-$$"
  # shellcheck disable=SC2064 # valeurs figées au moment de l'armement du trap
  trap "restore_back '$replicas'" EXIT

  kubectl -n "$namespace" scale deployment "$release-back" --replicas=0 >/dev/null
  kubectl -n "$namespace" wait --for=delete pod \
    -l "app.kubernetes.io/instance=$release,app.kubernetes.io/component=back" --timeout=120s >/dev/null

  # Même image que le back (déjà présente sur le nœud, avec `tar`), même utilisateur, mêmes protections.
  kubectl -n "$namespace" apply -f - >/dev/null <<YAML
apiVersion: v1
kind: Pod
metadata:
  name: $volume_pod
spec:
  restartPolicy: Never
  # La commande sleep ignore le signal d'arrêt: sans ce délai court, Kubernetes attendrait 30 s à chaque
  # suppression du pod, autant de coupure de service en plus. Les copies sont alors déjà terminées.
  # (Pas d'accent grave dans ce bloc: le shell l'exécuterait.)
  terminationGracePeriodSeconds: 1
  automountServiceAccountToken: false
  securityContext:
    runAsNonRoot: true
    runAsUser: 10001
    runAsGroup: 10001
    fsGroup: 10001
    seccompProfile:
      type: RuntimeDefault
  containers:
    - name: volume
      image: $image
      command: ["sleep", "600"]
      securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities:
          drop: [ALL]
      volumeMounts:
        - name: data
          mountPath: /data
  volumes:
    - name: data
      persistentVolumeClaim:
        claimName: $release-data
YAML
  kubectl -n "$namespace" wait --for=condition=Ready "pod/$volume_pod" --timeout=120s >/dev/null
}

restore_back() {
  kubectl -n "$namespace" delete pod "$volume_pod" --ignore-not-found --wait=true >/dev/null
  kubectl -n "$namespace" scale deployment "$release-back" --replicas="$1" >/dev/null
  kubectl -n "$namespace" rollout status deployment "$release-back" --timeout=180s >/dev/null
}

# Base PostgreSQL séparée (module Terraform `database`): StatefulSet `<release>-db`, pod `<release>-db-0`. Sauvegarde par
# pg_dump (copie cohérente, back en marche) ; restauration par pg_restore, back arrêté pour couper les connexions.
has_database() {
  kubectl -n "$namespace" get statefulset "$release-db" >/dev/null 2>&1
}

db_exec() { kubectl -n "$namespace" exec -i "$release-db-0" -- "$@"; }

# Arrête le back et programme sa remise en route à la sortie du script, réussie ou non.
stop_back() {
  local replicas
  replicas=$(kubectl -n "$namespace" get deployment "$release-back" -o jsonpath='{.spec.replicas}')
  # shellcheck disable=SC2064 # valeur figée au moment de l'armement du trap
  trap "start_back '$replicas'" EXIT
  kubectl -n "$namespace" scale deployment "$release-back" --replicas=0 >/dev/null
  kubectl -n "$namespace" wait --for=delete pod \
    -l "app.kubernetes.io/instance=$release,app.kubernetes.io/component=back" --timeout=120s >/dev/null
}

start_back() {
  kubectl -n "$namespace" scale deployment "$release-back" --replicas="$1" >/dev/null
  kubectl -n "$namespace" rollout status deployment "$release-back" --timeout=180s >/dev/null
}
