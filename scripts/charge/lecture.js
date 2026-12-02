// But: charge de lecture sur l'application déployée (front Caddy → back → PostgreSQL), pour dimensionner les instances
// et décider d'un HPA. Lecture seule: le test se rejoue sans nettoyage.
// Paramètres (variables d'environnement k6): BASE (URL du front), VUS (utilisateurs simultanés), DUREE (ex. 2m),
// PAUSE (secondes entre deux requêtes d'un utilisateur), PERSONNES et ORGANISATIONS (taille du jeu de données de
// scripts/charge/remplir.sql; 0 = base vide, seules les listes et la page d'accueil sont lues).
// Mélange avec données: 20 % page d'une liste de personnes, 15 % page d'organisations, 20 % une personne, 15 % ses
// organisations, 10 % les personnes d'une organisation, 10 % recherche par adresse, 10 % page d'accueil.
// Mélange sans données: 60 % liste des organisations, 25 % liste des personnes, 15 % page d'accueil.
import http from 'k6/http';
import { check, sleep } from 'k6';

export const options = {
  vus: Number(__ENV.VUS || 10),
  duration: __ENV.DUREE || '2m',
  discardResponseBodies: true, // l'injecteur partage le poste: ne pas lui faire garder les réponses
  summaryTrendStats: ['avg', 'min', 'med', 'max', 'p(90)', 'p(95)', 'p(99)'],
  thresholds: {
    http_req_failed: ['rate<0.01'],
    http_req_duration: ['p(95)<1000'],
  },
};

const base = __ENV.BASE || 'http://localhost:18081';
const pause = Number(__ENV.PAUSE || 0.1);
const personnes = Number(__ENV.PERSONNES || 0);
const organisations = Number(__ENV.ORGANISATIONS || 0);
const hasard = (n) => 1 + Math.floor(Math.random() * n);

function chemin() {
  const t = Math.random();
  if (!personnes || !organisations) {
    if (t < 0.6) return '/api/organizations';
    return t < 0.85 ? '/api/persons' : '/';
  }
  const personne = hasard(personnes);
  if (t < 0.2) return `/api/persons?page=${hasard(personnes / 20) - 1}`;
  if (t < 0.35) return `/api/organizations?page=${hasard(organisations / 20) - 1}`;
  if (t < 0.55) return `/api/persons/${1000000 + personne}`;
  if (t < 0.7) return `/api/persons/${1000000 + personne}/organizations`;
  if (t < 0.8) return `/api/organizations/${1000000 + hasard(organisations)}/persons`;
  if (t < 0.9) return `/api/persons/search/findByEmail?email=personne${personne}@example.net`;
  return '/';
}

export default function () {
  // `name`: regroupe les mesures, sinon chaque identifiant crée sa propre série (mémoire de k6).
  const url = chemin();
  const reponse = http.get(`${base}${url}`, { tags: { name: url.replace(/\d+|=.*$/g, 'N') } });
  check(reponse, { 'statut 200': (r) => r.status === 200 });
  sleep(pause);
}
