
import { Component, OnInit, ChangeDetectionStrategy, inject } from '@angular/core';
import { ActivatedRoute, Router, RouterLink } from '@angular/router';
import { FormsModule } from '@angular/forms';
import { Person, PersonService } from '../person.service';
import { Organization, OrganizationService } from '../organization.service';

@Component({
    selector: 'app-person-details',
    imports: [FormsModule, RouterLink],
    templateUrl: './person-details.component.html',
    changeDetection: ChangeDetectionStrategy.Eager,
    styleUrl: './person-details.component.css'
})
export class PersonDetailsComponent implements OnInit {
  private route = inject(ActivatedRoute);
  private personService = inject(PersonService);
  private organizationService = inject(OrganizationService);
  private router = inject(Router);

  person: Person = {
    id: undefined as (number | undefined),
    firstName: '',
    lastName: '',
    phone: '',
    email: '',
    bio: '',
    createdAt: new Date(),
    updatedAt: undefined as (Date | undefined),
    organizations: [] as (Organization[])
  };

  organizations: Organization[] = []
  selectedOrganization: Organization | null = null;
  isNew: boolean = false;
  errors: string[] = [];
  // « + » et « X » ne changent que l'écran ; l'API n'est appelée qu'à l'enregistrement.
  organizationsChanged: boolean = false;
  private removed: Organization[] = [];

  ngOnInit(): void {
    // Chargement ici et non dans le constructeur (Sonar S7059): un constructeur ne doit pas lancer d'appel
    // asynchrone, le composant n'est pas encore initialisé et le test ne peut pas le contrôler.
    this.organizationService.fetchAll()
      .then(orgs => this.organizations = orgs)
      .catch(error => this.reportError('Could not load the organizations.', error))

    const routeParams = this.route.snapshot.paramMap;
    const personIdParam = routeParams.get('personId');

    if (personIdParam === 'new') {
      this.isNew = true
    } else if (typeof personIdParam === 'string') {
      // Number.parseInt avec la base 10 explicite (Sonar S7773): même résultat qu'avant.
      const personId = Number.parseInt(personIdParam, 10)
      this.personService.fetchById(personId)
        .then(p => {
          this.person = p
          this.isNew = false
        })
        .catch(error => this.reportError('Could not load the person.', error))
    }
  }

  // L'action et la suite (navigation, rechargement) sont traitées séparément: si seule la suite échoue, le
  // message ne doit pas annoncer l'échec d'une action qui a réussi.
  // Un seul « Save » enregistre la personne et les changements de ses organisations, y compris celle sélectionnée
  // dans la liste sans avoir cliqué sur « + ».
  // L'action et la suite (liens, navigation) sont traitées séparément: si seule la suite échoue, le message ne doit
  // pas annoncer l'échec d'une action qui a réussi.
  async savePerson() {
    this.errors = []
    const wasNew = this.isNew
    if (this.selectedOrganization) this.addSelectedOrganization()
    const wanted = [...this.person.organizations]
    try {
      this.person = await this.personService.save({ ...this.person })
    } catch (error) {
      this.reportError('Could not save the person.', error)
      // L'écran garde la liste telle que choisie: un nouvel essai l'appliquera.
      return
    }
    // La route « persons/new » et « persons/:id » partagent le composant : ngOnInit ne repasse pas.
    this.isNew = false
    await this.unlinkOrganizations(this.removed)
    await this.linkOrganizations(wanted)
    this.removed = []
    this.organizationsChanged = false
    if (wasNew) {
      await this.router.navigate(["persons", this.person.id])
        .catch(error => this.reportError('The person is saved, but its page could not be opened.', error))
    }
  }

  // `this.person.organizations` est ici la liste que l'API vient de rendre.
  private async unlinkOrganizations(unwanted: Organization[]) {
    for (const org of unwanted) {
      if (org.id === undefined || !this.hasOrganization(org)) continue
      try {
        await this.organizationService.removePerson(org.id, this.person.id as number)
        this.person.organizations = this.person.organizations.filter(linked => linked.id !== org.id)
      } catch (error) {
        this.reportError(`The person is saved, but could not be removed from "${org.name}".`, error)
      }
    }
  }

  // Un lien après l'autre, et jamais deux fois : l'API ajoute à la liste sans écarter les doublons.
  private async linkOrganizations(wanted: Organization[]) {
    for (const org of wanted) {
      if (org.id === undefined || this.hasOrganization(org)) continue
      try {
        await this.organizationService.addPerson(org.id, this.person.id as number)
        this.person.organizations = [...this.person.organizations, org]
      } catch (error) {
        this.reportError(`The person is saved, but could not be added to "${org.name}".`, error)
      }
    }
  }

  private hasOrganization(org: Organization) {
    return this.person.organizations.some(linked => linked.id === org.id)
  }

  async deletePerson() {
    if (this.person.id === undefined) return
    this.errors = []
    try {
      await this.personService.deleteById(this.person.id)
    } catch (error) {
      this.reportError('Could not delete the person.', error)
      return
    }
    await this.router.navigate([""])
      .catch(error => this.reportError('The person is deleted, but the home page could not be opened.', error))
  }

  addSelectedOrganization() {
    const org = this.selectedOrganization
    if (org?.id === undefined) return
    this.selectedOrganization = null
    this.removed = this.removed.filter(dropped => dropped.id !== org.id)
    if (this.hasOrganization(org)) return
    this.person.organizations = [...this.person.organizations, org]
    this.organizationsChanged = true
  }

  removeOrganization(org: Organization) {
    if (org?.id === undefined) return
    this.person.organizations = this.person.organizations.filter(linked => linked.id !== org.id)
    this.removed.push(org)
    this.organizationsChanged = true
  }

  private reportError(message: string, error: unknown) {
    console.error(message, error)
    this.errors.push(message)
  }
}
