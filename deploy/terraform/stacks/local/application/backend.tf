# État local, un fichier par cluster et par environnement : le chemin est donné à `init` (scripts/lib/lib_tf_local.sh).
terraform {
  backend "local" {}
}
