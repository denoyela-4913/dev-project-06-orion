import { ComponentFixture, TestBed } from '@angular/core/testing';

import { PersonDetailsComponent } from './person-details.component';
import { provideHttpClientTesting } from '@angular/common/http/testing';
import { RouterTestingModule } from "@angular/router/testing";
import { provideHttpClient, withInterceptorsFromDi, withXhr } from '@angular/common/http';
import { OrganizationService } from '../organization.service';
import { PersonService } from '../person.service';
import { Router } from '@angular/router';


describe('IndividualDetailsComponent', () => {
  let component: PersonDetailsComponent;
  let fixture: ComponentFixture<PersonDetailsComponent>;

  beforeEach(async () => {
    await TestBed.configureTestingModule({
    imports: [PersonDetailsComponent, RouterTestingModule],
    providers: [provideHttpClient(withXhr(), withInterceptorsFromDi()), provideHttpClientTesting()]
})
      .compileComponents();

    fixture = TestBed.createComponent(PersonDetailsComponent);
    component = fixture.componentInstance;
    fixture.detectChanges();
  });

  it('should create', () => {
    expect(component).toBeTruthy();
  });

  describe('email field', () => {
    const typeEmail = async (value: string) => {
      const input: HTMLInputElement = fixture.nativeElement.querySelector('input[name="email"]');
      input.value = value;
      input.dispatchEvent(new Event('input'));
      fixture.detectChanges();
      await fixture.whenStable();
      fixture.detectChanges();
      return input;
    };
    const errorText = () => fixture.nativeElement.querySelector('input[name="email"]')
      .closest('.field').querySelector('.help.is-danger')?.textContent ?? '';

    it('should reject a value that is not an email address', async () => {
      const input = await typeEmail('not-an-email');

      expect(input.classList).toContain('is-danger');
      expect(errorText()).toContain('Email must be a valid email address.');
    });

    it('should accept a valid email address', async () => {
      const input = await typeEmail('jdoe@example.net');

      expect(input.classList).not.toContain('is-danger');
      expect(errorText()).toBe('');
    });

    it('should accept an empty email address (the field is optional)', async () => {
      const input = await typeEmail('');

      expect(input.classList).not.toContain('is-danger');
    });
  });

  describe('organization links', () => {
    const org = { id: 1, name: 'Orion', createdAt: new Date(), persons: [] };

    it('should list only the organizations of the person, not all of them', async () => {
      const other = { id: 3, name: 'Other', createdAt: new Date(), persons: [] };
      component.organizations = [org, other];
      component.person.organizations = [org];
      fixture.detectChanges();

      const rows = fixture.nativeElement.querySelectorAll('table tbody tr');
      expect(rows.length).toBe(1);
      expect(rows[0].textContent).toContain('Orion');
    });
  });

  describe('organizations of an existing person, applied by the save', () => {
    const org = { id: 1, name: 'Orion', createdAt: new Date(), persons: [] };
    const other = { id: 3, name: 'Other', createdAt: new Date(), persons: [] };
    let organizationService: OrganizationService;
    // Ce que l'API connaît : la fiche enregistrée est reliée à « Orion ».
    const stored = () => ({ ...component.person, id: 2, organizations: [org] });

    beforeEach(() => {
      organizationService = TestBed.inject(OrganizationService);
      vi.spyOn(organizationService, 'addPerson').mockResolvedValue(undefined);
      vi.spyOn(organizationService, 'removePerson').mockResolvedValue(undefined);
      vi.spyOn(TestBed.inject(PersonService), 'save').mockImplementation(async person => ({ ...person, id: 2, organizations: [org] }));
      component.person = stored();
      component.isNew = false;
    });

    it('should keep the unsaved fields and call nothing when the list changes', () => {
      component.person.bio = 'not saved yet';
      component.selectedOrganization = other;
      component.addSelectedOrganization();
      component.removeOrganization(org);
      fixture.detectChanges();

      expect(component.person.bio).toBe('not saved yet');
      expect(component.person.organizations).toEqual([other]);
      expect(organizationService.addPerson).not.toHaveBeenCalled();
      expect(organizationService.removePerson).not.toHaveBeenCalled();
      expect(fixture.nativeElement.textContent).toContain('Organization changes are applied when you save.');
    });

    it('should apply the additions and the removals on save', async () => {
      component.selectedOrganization = other;
      component.addSelectedOrganization();
      component.removeOrganization(org);
      await component.savePerson();
      fixture.detectChanges();

      expect(organizationService.removePerson).toHaveBeenCalledExactlyOnceWith(1, 2);
      expect(organizationService.addPerson).toHaveBeenCalledExactlyOnceWith(3, 2);
      expect(component.person.organizations).toEqual([other]);
      expect(fixture.nativeElement.textContent).not.toContain('Organization changes are applied when you save.');
    });

    it('should change nothing for an organization removed then added back', async () => {
      component.removeOrganization(org);
      component.selectedOrganization = org;
      component.addSelectedOrganization();
      await component.savePerson();

      expect(organizationService.removePerson).not.toHaveBeenCalled();
      expect(organizationService.addPerson).not.toHaveBeenCalled();
      expect(component.person.organizations).toEqual([org]);
    });

    it('should keep showing an organization that could not be removed', async () => {
      vi.spyOn(console, 'error').mockImplementation(() => undefined);
      vi.mocked(organizationService.removePerson).mockRejectedValue(new Error('refused'));
      component.removeOrganization(org);
      await component.savePerson();

      expect(component.errors).toEqual(['The person is saved, but could not be removed from "Orion".']);
      expect(component.person.organizations).toEqual([org]);
    });
  });

  describe('a new person and its organizations, in a single save', () => {
    const org = { id: 1, name: 'Orion', createdAt: new Date(), persons: [] };
    let organizationService: OrganizationService;
    let personService: PersonService;

    beforeEach(() => {
      organizationService = TestBed.inject(OrganizationService);
      personService = TestBed.inject(PersonService);
      vi.spyOn(organizationService, 'addPerson').mockResolvedValue(undefined);
      vi.spyOn(organizationService, 'removePerson').mockResolvedValue(undefined);
      vi.spyOn(personService, 'save').mockImplementation(async person => ({ ...person, id: 7, organizations: [] }));
      vi.spyOn(TestBed.inject(Router), 'navigate').mockResolvedValue(true);
      component.isNew = true;
    });

    const choose = () => {
      component.selectedOrganization = org;
      component.addSelectedOrganization();
    };

    it('should list an organization chosen before the first save, without calling the API', async () => {
      choose();
      choose();

      expect(component.person.organizations).toEqual([org]);
      expect(organizationService.addPerson).not.toHaveBeenCalled();
    });

    it('should drop a chosen organization before the first save, without calling the API', async () => {
      choose();
      component.removeOrganization(org);

      expect(component.person.organizations).toEqual([]);
      expect(organizationService.removePerson).not.toHaveBeenCalled();
    });

    it('should create the person then link the chosen organizations', async () => {
      choose();
      await component.savePerson();

      expect(organizationService.addPerson).toHaveBeenCalledExactlyOnceWith(1, 7);
      expect(component.person.organizations).toEqual([org]);
      expect(component.isNew).toBe(false);
      expect(component.errors).toEqual([]);
    });

    it('should also link an organization selected in the list but not yet added', async () => {
      component.selectedOrganization = org;
      await component.savePerson();

      expect(organizationService.addPerson).toHaveBeenCalledExactlyOnceWith(1, 7);
      expect(component.selectedOrganization).toBeNull();
    });

    it('should not link twice an organization the person already has', async () => {
      vi.mocked(personService.save).mockResolvedValue({ ...component.person, id: 7, organizations: [org] });
      component.isNew = false;
      component.person.id = 7;
      component.selectedOrganization = { ...org };
      await component.savePerson();

      expect(organizationService.addPerson).not.toHaveBeenCalled();
    });

    it('should say which organization could not be linked once the person is saved', async () => {
      vi.spyOn(console, 'error').mockImplementation(() => undefined);
      vi.mocked(organizationService.addPerson).mockRejectedValue(new Error('refused'));
      choose();
      await component.savePerson();

      expect(component.errors).toEqual(['The person is saved, but could not be added to "Orion".']);
      expect(component.person.id).toBe(7);
      expect(component.person.organizations).toEqual([]);
      expect(TestBed.inject(Router).navigate).toHaveBeenCalledWith(['persons', 7]);
    });
  });

  // Sonar Web:InputWithoutLabelCheck et Web:S6853: un lecteur d'écran ne peut annoncer un champ que si un
  // <label for> pointe vers son id.
  it('should give every form control a label', () => {
    const controls: HTMLElement[] = Array.from(fixture.nativeElement.querySelectorAll('input, select, textarea'));

    expect(controls.length).toBeGreaterThan(0);
    for (const control of controls) {
      expect(control.id, `control "${control.getAttribute('name')}" has no id`).not.toBe('');
      expect(fixture.nativeElement.querySelector(`label[for="${control.id}"]`),
        `control "${control.id}" has no label`).not.toBeNull();
    }
  });

  // Le clic doit être porté par le bouton: sur le texte seul, un clic au bord du bouton ou son activation au
  // clavier ne faisait rien.
  it('should add the selected organization when the add button itself is activated', () => {
    const add = vi.spyOn(component, 'addSelectedOrganization').mockImplementation(() => undefined);
    const button: HTMLButtonElement = fixture.nativeElement
      .querySelector('#organization-to-add').closest('.has-addons').querySelector('button');

    button.click();

    expect(add).toHaveBeenCalledTimes(1);
    // `type="button"`: le bouton est dans le formulaire de la personne et ne doit pas le soumettre.
    expect(button.type).toBe('button');
    expect(button.getAttribute('aria-label')).toBe('Add organization');
  });

  // Sonar Web:S5256: un tableau de données a besoin d'en-têtes de colonnes.
  it('should give every table a header cell', () => {
    component.person.organizations = [{ id: 1, name: 'Orion', createdAt: new Date(), persons: [] }];
    fixture.detectChanges();

    const tables: HTMLElement[] = Array.from(fixture.nativeElement.querySelectorAll('table'));
    expect(tables.length).toBeGreaterThan(0);
    for (const table of tables) {
      expect(table.querySelector('th')).not.toBeNull();
    }
  });

  // Sonar typescript:S7059: pas d'appel asynchrone dans le constructeur, on charge dans ngOnInit.
  it('should load the organizations in ngOnInit and not in the constructor', () => {
    const organizationService = TestBed.inject(OrganizationService);
    const fetchAll = vi.spyOn(organizationService, 'fetchAll').mockResolvedValue([]);

    const created = TestBed.createComponent(PersonDetailsComponent);
    expect(fetchAll).not.toHaveBeenCalled();

    created.detectChanges();
    expect(fetchAll).toHaveBeenCalledTimes(1);
  });
});
