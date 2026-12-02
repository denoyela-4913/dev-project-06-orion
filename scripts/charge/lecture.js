// But: charge de lecture sur l'application déployée (front Caddy → back → PostgreSQL), pour dimensionner les instances
// et décider d'un HPA. Lecture seule: aucune donnée créée, le test se rejoue sans nettoyage.
// Paramètres (variables d'environnement k6): BASE (URL du front), VUS (utilisateurs simultanés), DUREE (ex. 2m).
// Mélange: 60 % liste des organisations, 25 % liste des personnes, 15 % page d'accueil du front.
import http from 'k6/http';
import { check, sleep } from 'k6';

export const options = {
  vus: Number(__ENV.VUS || 10),
  duration: __ENV.DUREE || '2m',
  thresholds: {
    http_req_failed: ['rate<0.01'],
    http_req_duration: ['p(95)<1000'],
  },
};

const base = __ENV.BASE || 'http://localhost:18081';

export default function () {
  const tirage = Math.random();
  let chemin = '/';
  if (tirage < 0.6) chemin = '/api/organizations';
  else if (tirage < 0.85) chemin = '/api/persons';
  const reponse = http.get(`${base}${chemin}`);
  check(reponse, { 'statut 200': (r) => r.status === 200 });
  sleep(0.1); // un utilisateur n'enchaîne pas sans pause
}
