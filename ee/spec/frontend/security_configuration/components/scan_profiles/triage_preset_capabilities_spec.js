import Vue from 'vue';
import VueApollo from 'vue-apollo';
import { GlAlert, GlIcon, GlLink, GlPopover } from '@gitlab/ui';
import { stubComponent, RENDER_ALL_SLOTS_TEMPLATE } from 'helpers/stub_component';
import { mountExtended } from 'helpers/vue_test_utils_helper';
import createMockApollo from 'helpers/mock_apollo_helper';
import waitForPromises from 'helpers/wait_for_promises';
import { createMockDirective, getBinding } from 'helpers/vue_mock_directive';
import * as Sentry from '~/sentry/sentry_browser_wrapper';
import CrudComponent from '~/vue_shared/components/crud_component.vue';
import TriagePresetCapabilities from 'ee/security_configuration/components/scan_profiles/triage_preset_capabilities.vue';
import groupTriageAndRemediationFlowStatusesQuery from 'ee/security_configuration/graphql/scan_profiles/group_triage_and_remediation_flow_statuses.query.graphql';
import { TRIAGE_PRESET_CAPABILITY_GROUPS } from 'ee/security_configuration/constants';

Vue.use(VueApollo);

const ALL_TRIGGERS = TRIAGE_PRESET_CAPABILITY_GROUPS.flatMap((group) =>
  group.capabilities.map((capability) => capability.triggerType),
);

const presetTriggerSettings = ({
  severityLevel,
  runMode,
  dependencySeverityLevel,
  upgradePolicy,
  openMergeRequestsLimit,
  cooldown,
  cweClasses,
  falsePositiveConfidence,
}) => [
  ...[
    'SAST_FALSE_POSITIVE',
    'SAST_VULNERABILITY_RESOLUTION',
    'SECRET_DETECTION_FALSE_POSITIVE',
  ].map((triggerType) => ({
    triggerType,
    configuration: {
      severityLevel,
      runMode,
      cweClasses,
      falsePositiveConfidence,
    },
  })),
  {
    triggerType: 'SBOM_INGESTED',
    configuration: {
      severityLevel: dependencySeverityLevel,
      upgradePolicy,
      openMergeRequestsLimit,
      cooldown,
    },
  },
];

const HELP_TEXT =
  'Projects with Agentic Breaking Change Resolution turned on can also get major version upgrades.';

const flowStatusesResponse = (statuses = {}, flowNames = {}) => ({
  data: {
    group: {
      id: 'gid://gitlab/Group/1',
      triageAndRemediationFlowStatuses: ALL_TRIGGERS.map((triggerType) => ({
        triggerType,
        flowStatus: statuses[triggerType] ?? 'FLOW_ENABLED',
        flowName: flowNames[triggerType] ?? null,
      })),
    },
  },
});

describe('TriagePresetCapabilities', () => {
  let wrapper;
  let flowStatusesHandler;

  const createComponent = ({
    triggers = ALL_TRIGGERS,
    triggerSettings,
    handler = jest.fn().mockResolvedValue(flowStatusesResponse()),
    duoSettingsPath = '/groups/root/-/settings/gitlab_duo',
  } = {}) => {
    flowStatusesHandler = handler;

    wrapper = mountExtended(TriagePresetCapabilities, {
      apolloProvider: createMockApollo([
        [groupTriageAndRemediationFlowStatusesQuery, flowStatusesHandler],
      ]),
      propsData: { triggers, triggerSettings },
      provide: {
        groupFullPath: 'root/subgroup',
        rootGroupName: 'Tanuki Tech',
        duoSettingsPath,
        groupOwnersPath: '/groups/root/-/group_members?max_role=static-50',
      },
      stubs: {
        GlPopover: stubComponent(GlPopover, { template: RENDER_ALL_SLOTS_TEMPLATE }),
      },
      directives: {
        GlTooltip: createMockDirective('gl-tooltip'),
      },
    });
  };

  const findGroups = () => wrapper.findAllByTestId('capability-group');
  const findSection = () => wrapper.findComponent(CrudComponent);
  const findExpandAll = () => wrapper.findByTestId('expand-all-button');
  const findCapability = (triggerType) => wrapper.findByTestId(`capability-${triggerType}`);
  const findToggle = (triggerType) => findCapability(triggerType).findByTestId('capability-toggle');
  const findDetails = (triggerType) =>
    findCapability(triggerType).findByTestId('capability-details');
  const findInfoIcon = (triggerType) =>
    findCapability(triggerType).findByTestId('capability-info-icon');
  const findInfoTooltip = (triggerType) =>
    getBinding(
      findCapability(triggerType).findByTestId('capability-info-icon').element,
      'gl-tooltip',
    ).value;
  const findIcon = (triggerType) => findCapability(triggerType).findAllComponents(GlIcon).at(0);
  const findSummary = (triggerType) =>
    findCapability(triggerType).findByTestId('capability-summary');
  const findHelp = (triggerType) => findCapability(triggerType).findByTestId('capability-help');
  const findOffBadge = (triggerType) =>
    findCapability(triggerType).findByTestId('off-for-group-badge');
  const findAlert = () => wrapper.findComponent(GlAlert);
  const findAlertLines = () => wrapper.findAllByTestId('off-for-group-capability');
  const findOffPopover = (triggerType) =>
    findCapability(triggerType).findComponentByTestId('off-for-group-popover');

  beforeEach(() => {
    createComponent();
  });

  it('renders every capability under its heading', () => {
    const groups = findGroups().wrappers.map((group) => ({
      heading: group.find('h4').text(),
      capabilities: group.findAll('h5').wrappers.map((title) => title.text()),
    }));

    expect(groups).toEqual([
      {
        heading: 'SAST',
        capabilities: ['SAST false positive detection', 'SAST vulnerability resolution'],
      },
      { heading: 'Dependencies', capabilities: ['Dependency scanning auto-remediation'] },
      { heading: 'Secrets', capabilities: ['Secret detection false positive detection'] },
    ]);
  });

  describe('capabilities section', () => {
    it('renders a section with a title and a description', () => {
      expect(findSection().props()).toMatchObject({
        title: 'Capabilities',
        description: 'What this profile turns on, and when each one runs.',
        isCollapsible: false,
      });
    });

    it('shows the Expand all button', () => {
      expect(findExpandAll().text()).toBe('Expand all');
    });

    describe('with no capabilities', () => {
      beforeEach(() => {
        createComponent({ triggers: [] });
      });

      it('hides the Expand all button', () => {
        expect(findExpandAll().exists()).toBe(false);
      });
    });
  });

  describe('capability details', () => {
    beforeEach(() => {
      createComponent({
        triggerSettings: presetTriggerSettings({
          severityLevel: 'HIGH',
          runMode: 'MANUAL',
          dependencySeverityLevel: 'HIGH',
          upgradePolicy: 'MINOR',
          openMergeRequestsLimit: 5,
          cooldown: 7,
          cweClasses: [],
          falsePositiveConfidence: 'LIKELY_FALSE_POSITIVE',
        }),
      });
    });

    it('collapses every capability by default', () => {
      expect(findDetails('SAST_FALSE_POSITIVE').isVisible()).toBe(false);
      expect(findToggle('SAST_FALSE_POSITIVE').attributes('aria-expanded')).toBe('false');
    });

    it('labels the toggle with the capability name', () => {
      expect(findToggle('SBOM_INGESTED').attributes('aria-label')).toBe(
        'Expand Dependency scanning auto-remediation',
      );
    });

    it('links the toggle to its details', () => {
      expect(findToggle('SBOM_INGESTED').attributes('aria-controls')).toBe(
        findDetails('SBOM_INGESTED').attributes('id'),
      );
    });

    describe('when a capability is expanded', () => {
      beforeEach(async () => {
        await findToggle('SAST_FALSE_POSITIVE').trigger('click');
      });

      it('shows only the details of that capability', () => {
        expect(findDetails('SAST_FALSE_POSITIVE').isVisible()).toBe(true);
        expect(findDetails('SBOM_INGESTED').isVisible()).toBe(false);
      });

      it('marks the toggle as expanded', () => {
        expect(findToggle('SAST_FALSE_POSITIVE').attributes('aria-expanded')).toBe('true');
        expect(findToggle('SAST_FALSE_POSITIVE').attributes('aria-label')).toBe(
          'Collapse SAST false positive detection',
        );
      });

      it('does not repeat the description and the note', () => {
        expect(findDetails('SAST_FALSE_POSITIVE').findAll('p')).toHaveLength(0);
      });

      it('shows the severity, the run mode and the CWE class targeting', () => {
        expect(
          findDetails('SAST_FALSE_POSITIVE')
            .findAllByTestId('setting-label')
            .wrappers.map((term) => term.text()),
        ).toEqual(['Severity', 'Run mode', 'CWE class targeting']);
        expect(
          findDetails('SAST_FALSE_POSITIVE')
            .findAllByTestId('capability-setting')
            .wrappers.map((value) => value.text()),
        ).toEqual(['CriticalHigh', 'On demand', 'All CWE classes']);
      });

      it('lists the targeted CWE classes and keeps them out of the summary', async () => {
        createComponent({
          triggerSettings: presetTriggerSettings({
            severityLevel: 'HIGH',
            runMode: 'MANUAL',
            cweClasses: ['CWE-79', 'CWE-89'],
          }),
        });
        await findToggle('SAST_VULNERABILITY_RESOLUTION').trigger('click');

        expect(
          findDetails('SAST_VULNERABILITY_RESOLUTION')
            .findAllByTestId('capability-setting')
            .wrappers.map((value) => value.text())[2],
        ).toBe('CWE-79, CWE-89');
        expect(findSummary('SAST_VULNERABILITY_RESOLUTION').text()).toBe(
          'High and above · On demand',
        );
      });

      it('shows the false-positive assessment of resolution', async () => {
        await findToggle('SAST_VULNERABILITY_RESOLUTION').trigger('click');

        const details = findDetails('SAST_VULNERABILITY_RESOLUTION');

        expect(
          details.findAllByTestId('setting-label').wrappers.map((term) => term.text()),
        ).toEqual(['Severity', 'Run mode', 'CWE class targeting', 'False-positive assessment']);
        expect(
          details
            .findAllByTestId('capability-setting')
            .wrappers.map((value) => value.text())
            .pop(),
        ).toBe('Likely false positive');
      });

      it.each`
        falsePositiveConfidence        | assessment
        ${'LIKELY_NOT_FALSE_POSITIVE'} | ${'Likely not a false positive'}
        ${null}                        | ${'Likely not a false positive, or assessment failed'}
      `('shows $assessment', async ({ falsePositiveConfidence, assessment }) => {
        createComponent({
          triggerSettings: presetTriggerSettings({
            severityLevel: 'HIGH',
            runMode: 'MANUAL',
            falsePositiveConfidence,
          }),
        });
        await findToggle('SAST_VULNERABILITY_RESOLUTION').trigger('click');

        expect(
          findDetails('SAST_VULNERABILITY_RESOLUTION')
            .findAllByTestId('capability-setting')
            .wrappers.map((value) => value.text())
            .pop(),
        ).toBe(assessment);
      });

      it('explains the false-positive assessment in a tooltip', async () => {
        await findToggle('SAST_VULNERABILITY_RESOLUTION').trigger('click');

        const icons = findDetails('SAST_VULNERABILITY_RESOLUTION').findAllByTestId(
          'setting-help-icon',
        );

        expect(icons).toHaveLength(1);
        expect(icons.at(0).attributes('aria-label')).toBe('About False-positive assessment');
        expect(getBinding(icons.at(0).element, 'gl-tooltip').value).toBe(
          'Only findings with this false-positive assessment are resolved.',
        );
      });

      it('does not show them for false positive detection', async () => {
        await findToggle('SAST_FALSE_POSITIVE').trigger('click');

        expect(findDetails('SAST_FALSE_POSITIVE').findAllByTestId('setting-label')).toHaveLength(3);
      });

      it('does not show CWE class targeting for secret detection', async () => {
        await findToggle('SECRET_DETECTION_FALSE_POSITIVE').trigger('click');

        expect(
          findDetails('SECRET_DETECTION_FALSE_POSITIVE')
            .findAllByTestId('setting-label')
            .wrappers.map((term) => term.text()),
        ).toEqual(['Severity', 'Run mode']);
      });

      it('shows the severity levels as chips', () => {
        expect(
          findDetails('SAST_FALSE_POSITIVE')
            .findAllByTestId('capability-severity')
            .wrappers.map((chip) => chip.text()),
        ).toEqual(['Critical', 'High']);
      });

      it('collapses the capability again', async () => {
        await findToggle('SAST_FALSE_POSITIVE').trigger('click');

        expect(findDetails('SAST_FALSE_POSITIVE').isVisible()).toBe(false);
      });
    });

    it('shows the settings of dependency remediation', async () => {
      await findToggle('SBOM_INGESTED').trigger('click');

      const details = findDetails('SBOM_INGESTED');

      expect(details.findAllByTestId('setting-label').wrappers.map((term) => term.text())).toEqual([
        'Severity',
        'Upgrade policy',
        'Cooldown',
        'Open merge requests',
      ]);
      expect(
        details.findAllByTestId('capability-setting').wrappers.map((value) => value.text()),
      ).toEqual(['CriticalHigh', 'Minor and patch versions', '7 days', 'Up to 5 open MRs']);
    });

    it('explains the cooldown in a tooltip', async () => {
      await findToggle('SBOM_INGESTED').trigger('click');

      const icons = findDetails('SBOM_INGESTED').findAllByTestId('setting-help-icon');

      expect(icons).toHaveLength(1);
      expect(icons.at(0).attributes('aria-label')).toBe('About Cooldown');
      expect(getBinding(icons.at(0).element, 'gl-tooltip').value).toBe(
        'Minimum number of days after a package is released before it can be used.',
      );
    });

    it('shows no cooldown when it is 0 and keeps it out of the summary', async () => {
      createComponent({
        triggerSettings: presetTriggerSettings({
          severityLevel: 'HIGH',
          runMode: 'MANUAL',
          dependencySeverityLevel: 'HIGH',
          upgradePolicy: 'MINOR',
          openMergeRequestsLimit: 5,
          cooldown: 0,
        }),
      });
      await findToggle('SBOM_INGESTED').trigger('click');

      expect(
        findDetails('SBOM_INGESTED')
          .findAllByTestId('capability-setting')
          .wrappers.map((value) => value.text()),
      ).toContain('No cooldown');
      expect(
        findCapability('SBOM_INGESTED').find('[data-testid="capability-summary"]').text(),
      ).toBe('High and above · Minor and patch versions · Up to 5 open MRs');
    });

    it('shows no settings without trigger settings', async () => {
      createComponent();
      await findToggle('SAST_FALSE_POSITIVE').trigger('click');

      expect(findDetails('SAST_FALSE_POSITIVE').find('dl').exists()).toBe(false);
    });

    describe('Expand all', () => {
      beforeEach(async () => {
        await findExpandAll().trigger('click');
      });

      it.each(ALL_TRIGGERS)('expands %s', (triggerType) => {
        expect(findDetails(triggerType).isVisible()).toBe(true);
      });

      it('turns into Collapse all', () => {
        expect(findExpandAll().text()).toBe('Collapse all');
      });

      it('collapses every capability with Collapse all', async () => {
        await findExpandAll().trigger('click');

        expect(ALL_TRIGGERS.map((triggerType) => findDetails(triggerType).isVisible())).toEqual(
          ALL_TRIGGERS.map(() => false),
        );
        expect(findExpandAll().text()).toBe('Expand all');
      });

      it('shows Expand all again once one capability is collapsed', async () => {
        await findToggle('SBOM_INGESTED').trigger('click');

        expect(findExpandAll().text()).toBe('Expand all');
      });
    });

    it('turns Expand all into Collapse all once every capability is expanded one by one', async () => {
      await Promise.all(
        ALL_TRIGGERS.map((triggerType) => findToggle(triggerType).trigger('click')),
      );

      expect(findExpandAll().text()).toBe('Collapse all');
    });
  });

  it('renders an icon for each capability', () => {
    const icons = [
      'SAST_FALSE_POSITIVE',
      'SAST_VULNERABILITY_RESOLUTION',
      'SBOM_INGESTED',
      'SECRET_DETECTION_FALSE_POSITIVE',
    ].map((triggerType) => findIcon(triggerType).props('name'));

    expect(icons).toEqual(['false-positive', 'merge-request', 'package', 'key']);
  });

  it('renders the capability name in its info icon label', () => {
    expect(findInfoIcon('SBOM_INGESTED').attributes('aria-label')).toBe(
      'About Dependency scanning auto-remediation',
    );
  });

  it.each`
    triggerType                          | description                                                                   | note
    ${'SAST_FALSE_POSITIVE'}             | ${'Flags likely false positives, reviewing each SAST vulnerability.'}         | ${'Analysis is performed by AI.'}
    ${'SAST_VULNERABILITY_RESOLUTION'}   | ${'Opens a fix merge request that rewrites vulnerable code.'}                 | ${'Fixes are generated by AI.'}
    ${'SBOM_INGESTED'}                   | ${'Opens a fix merge request that updates the dependency to a safe version.'} | ${'Updates the dependency version without AI, so no credits are spent.'}
    ${'SECRET_DETECTION_FALSE_POSITIVE'} | ${'Flags likely false positives, reviewing each detected secret.'}            | ${'Analysis is performed by AI.'}
  `(
    'shows the description and note of $triggerType in a tooltip',
    ({ triggerType, description, note }) => {
      expect(findInfoTooltip(triggerType)).toBe(`${description} ${note}`);
    },
  );

  it('shows no summary without trigger settings', () => {
    expect(findSummary('SAST_FALSE_POSITIVE').exists()).toBe(false);
  });

  it('says no settings are configured in the details without trigger settings', () => {
    expect(findDetails('SAST_FALSE_POSITIVE').findByTestId('capability-no-settings').text()).toBe(
      'No settings configured.',
    );
  });

  describe.each`
    preset            | severityLevel | runMode     | dependencySeverityLevel | upgradePolicy | openMergeRequestsLimit | summary                           | dependencySummary                                                        | helpText
    ${'Conservative'} | ${'HIGH'}     | ${'MANUAL'} | ${'HIGH'}               | ${'MINOR'}    | ${5}                   | ${'High and above · On demand'}   | ${'High and above · Minor and patch versions · Up to 5 open MRs'}        | ${HELP_TEXT}
    ${'Standard'}     | ${'MEDIUM'}   | ${'AUTO'}   | ${'HIGH'}               | ${'MINOR'}    | ${30}                  | ${'Medium and above · Automatic'} | ${'High and above · Minor and patch versions · Up to 30 open MRs'}       | ${HELP_TEXT}
    ${'Proactive'}    | ${'INFO'}     | ${'AUTO'}   | ${'INFO'}               | ${'MAJOR'}    | ${30}                  | ${'All severities · Automatic'}   | ${'Low and above · Major, minor and patch versions · Up to 30 open MRs'} | ${null}
  `(
    'with the $preset preset',
    ({
      severityLevel,
      runMode,
      dependencySeverityLevel,
      upgradePolicy,
      openMergeRequestsLimit,
      summary,
      dependencySummary,
      helpText,
    }) => {
      beforeEach(() => {
        createComponent({
          triggerSettings: presetTriggerSettings({
            severityLevel,
            runMode,
            dependencySeverityLevel,
            upgradePolicy,
            openMergeRequestsLimit,
          }),
        });
      });

      it.each([
        'SAST_VULNERABILITY_RESOLUTION',
        'SAST_FALSE_POSITIVE',
        'SECRET_DETECTION_FALSE_POSITIVE',
      ])('shows the severity scope and run mode of %s', (triggerType) => {
        expect(findSummary(triggerType).text()).toBe(summary);
        expect(findHelp(triggerType).exists()).toBe(false);
      });

      it('shows the summary of dependency remediation', () => {
        expect(findSummary('SBOM_INGESTED').text()).toBe(dependencySummary);
      });

      it('shows the upgrade help of dependency remediation', () => {
        const help = findHelp('SBOM_INGESTED');

        expect(help.exists() ? help.text() : null).toBe(helpText);
      });
    },
  );

  it('shows an unknown dependency severity as low', () => {
    createComponent({
      triggerSettings: presetTriggerSettings({
        dependencySeverityLevel: 'UNKNOWN',
        upgradePolicy: 'MINOR',
        openMergeRequestsLimit: 5,
      }),
    });

    expect(findSummary('SBOM_INGESTED').text()).toBe(
      'Low and above · Minor and patch versions · Up to 5 open MRs',
    );
  });

  it('shows a limit of one open MR in the singular', () => {
    createComponent({
      triggerSettings: presetTriggerSettings({
        dependencySeverityLevel: 'HIGH',
        upgradePolicy: 'MINOR',
        openMergeRequestsLimit: 1,
      }),
    });

    expect(findSummary('SBOM_INGESTED').text()).toBe(
      'High and above · Minor and patch versions · Up to 1 open MR',
    );
  });

  describe('with some triggers off', () => {
    beforeEach(() => {
      createComponent({
        triggers: ['SAST_FALSE_POSITIVE', 'SECRET_DETECTION_FALSE_POSITIVE'],
      });
    });

    it('hides the capability of an off trigger', () => {
      expect(findCapability('SAST_FALSE_POSITIVE').exists()).toBe(true);
      expect(findCapability('SAST_VULNERABILITY_RESOLUTION').exists()).toBe(false);
    });

    it('hides a group with every trigger off', () => {
      expect(findGroups().wrappers.map((group) => group.find('h4').text())).toEqual([
        'SAST',
        'Secrets',
      ]);
    });
  });

  describe('flow statuses of the group', () => {
    it('fetches the flow statuses of the group', async () => {
      await waitForPromises();

      expect(flowStatusesHandler).toHaveBeenCalledWith({ fullPath: 'root/subgroup' });
    });

    describe('when every capability is on', () => {
      beforeEach(async () => {
        await waitForPromises();
      });

      it('shows no badge', () => {
        expect(wrapper.findByTestId('off-for-group-badge').exists()).toBe(false);
      });

      it('shows no alert', () => {
        expect(findAlert().exists()).toBe(false);
      });
    });

    describe('when some capabilities are off for the group', () => {
      const handler = () =>
        jest.fn().mockResolvedValue(
          flowStatusesResponse(
            {
              SECRET_DETECTION_FALSE_POSITIVE: 'FLOW_NOT_ENABLED',
              SAST_FALSE_POSITIVE: 'FOUNDATIONAL_FLOWS_DISABLED',
              SBOM_INGESTED: 'FLOW_UNAVAILABLE',
            },
            { SAST_FALSE_POSITIVE: 'SAST False Positive Detection' },
          ),
        );

      describe('and the user can change GitLab Duo settings', () => {
        beforeEach(async () => {
          createComponent({ handler: handler() });
          await waitForPromises();
        });

        it.each`
          triggerType                          | isOff
          ${'SAST_FALSE_POSITIVE'}             | ${true}
          ${'SAST_VULNERABILITY_RESOLUTION'}   | ${false}
          ${'SBOM_INGESTED'}                   | ${false}
          ${'SECRET_DETECTION_FALSE_POSITIVE'} | ${true}
        `('shows the Off for group badge on $triggerType: $isOff', ({ triggerType, isOff }) => {
          expect(findOffBadge(triggerType).exists()).toBe(isOff);
        });

        it('shows the badge label', () => {
          expect(findOffBadge('SAST_FALSE_POSITIVE').text()).toBe('Off for group');
        });

        it('shows one info alert', () => {
          expect(findAlert().props()).toMatchObject({
            variant: 'info',
            title: "Some capabilities won't run yet",
            dismissible: false,
          });
        });

        it('links each off capability to GitLab Duo settings', () => {
          expect(findAlertLines().wrappers.map((line) => line.text())).toEqual([
            'SAST false positive detection is off for Tanuki Tech. Turn on SAST False Positive Detection in GitLab Duo settings.',
            'Secret detection false positive detection is off for Tanuki Tech. Turn it on in GitLab Duo settings.',
          ]);
          expect(
            findAlertLines().wrappers.map((line) => line.findComponent(GlLink).attributes('href')),
          ).toEqual(['/groups/root/-/settings/gitlab_duo', '/groups/root/-/settings/gitlab_duo']);
        });

        it('renders each capability name in bold', () => {
          expect(findAlertLines().wrappers.map((line) => line.find('strong').text())).toEqual([
            'SAST false positive detection',
            'Secret detection false positive detection',
          ]);
        });

        it('renders the badge as a button', () => {
          expect(findOffBadge('SAST_FALSE_POSITIVE').element.tagName).toBe('BUTTON');
          expect(findOffBadge('SAST_FALSE_POSITIVE').attributes('type')).toBe('button');
        });

        it('links each Off for group popover to its own badge', () => {
          const ids = ['SAST_FALSE_POSITIVE', 'SECRET_DETECTION_FALSE_POSITIVE'].map(
            (triggerType) => {
              const id = findOffBadge(triggerType).attributes('id');

              expect(findOffPopover(triggerType).props('target')).toBe(id);

              return id;
            },
          );

          expect(ids[0]).not.toBe(ids[1]);
        });

        it('shows what Off for group means in its popover', () => {
          expect(findOffPopover('SAST_FALSE_POSITIVE').props('title')).toBe('Off for group');
          expect(findOffPopover('SAST_FALSE_POSITIVE').text()).toBe(
            "On in this profile, but turned off for Tanuki Tech, so it won't run.",
          );
        });
      });

      describe('and the user cannot change GitLab Duo settings', () => {
        beforeEach(async () => {
          createComponent({ handler: handler(), duoSettingsPath: null });
          await waitForPromises();
        });

        it('shows the ask a group Owner line', () => {
          expect(findAlertLines().at(0).text()).toBe(
            'SAST false positive detection is off for Tanuki Tech. Ask a group Owner to turn this on.',
          );
          expect(wrapper.findByTestId('duo-settings-link').exists()).toBe(false);
        });

        it('links to the group Owners path', () => {
          expect(findAlertLines().at(0).findComponent(GlLink).attributes('href')).toBe(
            '/groups/root/-/group_members?max_role=static-50',
          );
        });
      });

      it('hides an off capability the preset leaves out', async () => {
        createComponent({ handler: handler(), triggers: ['SECRET_DETECTION_FALSE_POSITIVE'] });
        await waitForPromises();

        expect(findAlertLines()).toHaveLength(1);
      });
    });

    describe('when the flow statuses fail to load', () => {
      const error = new Error('GraphQL error');

      beforeEach(async () => {
        jest.spyOn(Sentry, 'captureException');
        createComponent({ handler: jest.fn().mockRejectedValue(error) });
        await waitForPromises();
      });

      it('handles the error by reporting it', () => {
        expect(Sentry.captureException).toHaveBeenCalledWith(error);
      });

      it('shows no alert', () => {
        expect(findAlert().exists()).toBe(false);
      });
    });

    describe('when the flow statuses are null', () => {
      beforeEach(async () => {
        createComponent({
          handler: jest.fn().mockResolvedValue({
            data: {
              group: { id: 'gid://gitlab/Group/1', triageAndRemediationFlowStatuses: null },
            },
          }),
        });
        await waitForPromises();
      });

      it('shows no badge', () => {
        expect(wrapper.findByTestId('off-for-group-badge').exists()).toBe(false);
      });

      it('shows no alert', () => {
        expect(findAlert().exists()).toBe(false);
      });
    });
  });
});
