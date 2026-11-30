import Vue, { nextTick } from 'vue';
import VueApollo from 'vue-apollo';
import { shallowMount } from '@vue/test-utils';
import createMockApollo, { createControlledMockApollo } from 'helpers/mock_apollo_helper';
import {
  HIGHLIGHT_CLASS_NAME,
  HIGHLIGHT_TOP_CLASS_NAME,
  HIGHLIGHT_BOTTOM_CLASS_NAME,
  MAX_BLAME_LINES,
} from '~/blob/components/blob_viewers/constants';
import SimpleViewer from '~/blob/components/blob_viewers/simple_viewer.vue';
import waitForPromises from 'helpers/wait_for_promises';
import * as urlUtility from '~/lib/utils/url_utility';
import { createAlert } from '~/alert';
import blameDataQuery from '~/blob/components/source_viewer/queries/blame_data.query.graphql';
import Blame from '~/blob/components/source_viewer/components/blame_info.vue';

import { BLAME_DATA_QUERY_RESPONSE_MOCK } from './mock_data';

jest.mock('~/alert');

Vue.use(VueApollo);

describe('Blob Simple Viewer component', () => {
  let wrapper;
  let fakeApollo;
  const contentMock = `<span id="LC1">First</span>\n<span id="LC2">Second</span>\n<span id="LC3">Third</span>`;
  const blobHash = 'foo-bar';

  const blameDataQueryHandlerSuccess = jest.fn().mockResolvedValue(BLAME_DATA_QUERY_RESPONSE_MOCK);
  const blameDataQueryHandlerError = jest.fn().mockRejectedValue(new Error('GraphQL error'));

  function createComponent({
    content = contentMock,
    showBlame = false,
    blamePath = '/blame/foo-bar',
    isBlameLinkHidden = false,
    isRawContent = false,
    propsData = {},
    blameQueryHandler = blameDataQueryHandlerSuccess,
    apolloProvider = createMockApollo([[blameDataQuery, blameQueryHandler]]),
  } = {}) {
    fakeApollo = apolloProvider;

    wrapper = shallowMount(SimpleViewer, {
      apolloProvider: fakeApollo,
      provide: {
        blobHash,
      },
      propsData: {
        content,
        type: 'text',
        fileName: 'test.js',
        isRawContent,
        isBlameLinkHidden,
        blamePath,
        blobPath: 'podfile',
        projectPath: 'test',
        currentRef: 'test',
        lineNumbers: 3,
        showBlame,
        ...propsData,
      },
    });
  }
  const findBlameComponents = () => wrapper.findAllComponents(Blame);
  const findBlameLinks = () => wrapper.findAll('.file-line-blame');

  it('does not fail if content is empty', () => {
    const spy = jest.spyOn(window.console, 'error');
    createComponent({ content: '' });
    expect(spy).not.toHaveBeenCalled();
  });

  describe('rendering', () => {
    beforeEach(() => {
      createComponent();
    });

    it('matches the snapshot', () => {
      expect(wrapper.element).toMatchSnapshot();
    });

    it('renders exactly three lines', () => {
      expect(wrapper.findAll('.file-line-num')).toHaveLength(3);
    });

    it('renders a blame link for each line with correct href attribute', () => {
      expect(findBlameLinks()).toHaveLength(3);
      expect(findBlameLinks().at(0).attributes('href')).toBe('/blame/foo-bar#L1');
    });

    it('does not render blame link when `isBlameLinkHidden` prop set to true', () => {
      createComponent({ isBlameLinkHidden: true });
      expect(findBlameLinks()).toHaveLength(0);
    });

    it('renders the content without transformations', () => {
      expect(wrapper.html()).toContain(contentMock);
    });

    it('does not render a Blame component when `showBlame: false`', async () => {
      await waitForPromises();
      expect(findBlameComponents()).toHaveLength(0);
    });

    describe('Blame component', () => {
      beforeEach(() => {
        jest.spyOn(urlUtility, 'getParameterByName').mockReturnValue('true');
        createComponent({ propsData: { showBlame: true } });
      });
      it('renders a Blame component with correct props', async () => {
        await waitForPromises();
        const blameInfo =
          BLAME_DATA_QUERY_RESPONSE_MOCK.data.project.repository.blobs.nodes[0].blame.groups;

        expect(findBlameComponents().at(0).exists()).toBe(true);
        expect(findBlameComponents().at(0).props()).toMatchObject({
          blameInfo,
        });
      });

      it('calls the blame data query', async () => {
        await waitForPromises();
        expect(blameDataQueryHandlerSuccess).toHaveBeenCalledTimes(1);
        expect(blameDataQueryHandlerSuccess).toHaveBeenCalledWith(
          expect.objectContaining({
            filePath: 'podfile',
            fromLine: 1,
            fullPath: 'test',
            ref: 'test',
            toLine: MAX_BLAME_LINES,
            ignoreRevs: true,
          }),
        );
      });

      it('preloads blame data', async () => {
        jest.clearAllMocks();
        createComponent({ propsData: { showBlame: false, shouldPreloadBlame: true } });
        await waitForPromises();

        expect(blameDataQueryHandlerSuccess).toHaveBeenCalledWith(
          expect.objectContaining({
            filePath: 'podfile',
            fromLine: 1,
            fullPath: 'test',
            ref: 'test',
            toLine: MAX_BLAME_LINES,
          }),
        );
      });

      it('if there is more than 100 lines it calls query as many time as needed', async () => {
        createComponent({ propsData: { showBlame: true, lineNumbers: 201 } });
        await waitForPromises();
        await waitForPromises();
        expect(blameDataQueryHandlerSuccess).toHaveBeenCalledTimes(4);
      });

      it('shows error alert when blame query fails', async () => {
        createAlert.mockClear();
        createComponent({
          propsData: { showBlame: true },
          blameQueryHandler: blameDataQueryHandlerError,
        });
        await waitForPromises();

        expect(createAlert).toHaveBeenCalledWith({
          message: 'Unable to load blame information. Please try again.',
          parent: expect.any(HTMLElement),
          dismissible: false,
          captureError: true,
          error: expect.any(Error),
        });
      });

      it('shows backend error message when GraphQL error has message', async () => {
        const backendErrorMessage = 'Error message from backend.';
        const graphQLError = {
          graphQLErrors: [{ message: backendErrorMessage }],
        };
        const blameDataQueryHandlerWithGraphQLError = jest.fn().mockRejectedValue(graphQLError);

        createAlert.mockClear();
        createComponent({
          propsData: { showBlame: true },
          blameQueryHandler: blameDataQueryHandlerWithGraphQLError,
        });
        await waitForPromises();

        expect(createAlert).toHaveBeenCalledWith({
          message: backendErrorMessage,
          parent: expect.any(HTMLElement),
          dismissible: false,
          captureError: true,
          error: graphQLError,
        });
      });
    });
  });

  describe('blame requests for a file longer than one range', () => {
    const lineNumbers = 250; // three ranges of MAX_BLAME_LINES
    let blameQueryHandler;
    let resolveAll;
    let resolveQuery;
    let rejectQuery;

    const createWalkingComponent = (propsData) => {
      blameQueryHandler = jest.fn().mockReturnValue(BLAME_DATA_QUERY_RESPONSE_MOCK);
      let apolloProvider;
      ({ apolloProvider, resolveAll, resolveQuery, rejectQuery } = createControlledMockApollo([
        [blameDataQuery, blameQueryHandler],
      ]));
      createComponent({ propsData: { lineNumbers, ...propsData }, apolloProvider });
      return waitForPromises();
    };

    it('requests every range, one at a time, while blame is shown', async () => {
      await createWalkingComponent({ showBlame: true });

      expect(blameQueryHandler).toHaveBeenCalledTimes(1);

      await resolveAll();

      expect(blameQueryHandler).toHaveBeenCalledTimes(3);
      expect(blameQueryHandler).toHaveBeenLastCalledWith(
        expect.objectContaining({ fromLine: 201, toLine: 300 }),
      );
    });

    it('preloads only the first range while blame is hidden', async () => {
      await createWalkingComponent({ shouldPreloadBlame: true });
      await resolveAll();

      expect(blameQueryHandler).toHaveBeenCalledTimes(1);
    });

    it('stops requesting once blame is turned off during a request', async () => {
      await createWalkingComponent({ shouldPreloadBlame: true, showBlame: true });
      await wrapper.setProps({ showBlame: false });
      await resolveAll();

      expect(blameQueryHandler).toHaveBeenCalledTimes(1);
    });

    it('keeps one walk when blame is toggled during a request', async () => {
      await createWalkingComponent({ shouldPreloadBlame: true, showBlame: true });
      await wrapper.setProps({ showBlame: false });
      await wrapper.setProps({ showBlame: true });
      await resolveQuery(blameDataQuery);

      expect(blameQueryHandler).toHaveBeenCalledTimes(2);
      expect(blameQueryHandler).toHaveBeenLastCalledWith(
        expect.objectContaining({ fromLine: 101, toLine: 200 }),
      );
    });

    it('stops on an error and retries the same range when blame is shown again', async () => {
      createAlert.mockClear();
      await createWalkingComponent({ showBlame: true });
      await resolveQuery(blameDataQuery);
      await rejectQuery(blameDataQuery, new Error('GraphQL error'));

      expect(blameQueryHandler).toHaveBeenCalledTimes(2);
      expect(createAlert).toHaveBeenCalledTimes(1);

      await wrapper.setProps({ showBlame: false });

      expect(blameQueryHandler).toHaveBeenCalledTimes(2);

      await wrapper.setProps({ showBlame: true });

      expect(blameQueryHandler).toHaveBeenCalledTimes(3);
      expect(blameQueryHandler).toHaveBeenLastCalledWith(
        expect.objectContaining({ fromLine: 101, toLine: 200 }),
      );
    });

    it('stops requesting once the viewer is destroyed', async () => {
      await createWalkingComponent({ showBlame: true });
      wrapper.destroy();
      await resolveAll();

      expect(blameQueryHandler).toHaveBeenCalledTimes(1);
    });

    it('shows no alert when a request fails after the viewer is destroyed', async () => {
      createAlert.mockClear();
      await createWalkingComponent({ showBlame: true });
      wrapper.destroy();
      await rejectQuery(blameDataQuery, new Error('GraphQL error'));

      expect(createAlert).not.toHaveBeenCalled();
    });
  });

  describe('functionality', () => {
    const scrollIntoViewMock = jest.fn();
    HTMLElement.prototype.scrollIntoView = scrollIntoViewMock;

    beforeEach(() => {
      window.location.hash = '#LC2';
      createComponent();
    });

    afterEach(() => {
      window.location.hash = '';
    });

    it('scrolls to requested line when rendered', () => {
      const linetoBeHighlighted = wrapper.find('#LC2');
      expect(scrollIntoViewMock).toHaveBeenCalled();
      expect(wrapper.vm.highlightedLines).toContain(linetoBeHighlighted.element);
      expect(linetoBeHighlighted.classes()).toEqual(
        expect.arrayContaining([
          HIGHLIGHT_CLASS_NAME,
          HIGHLIGHT_TOP_CLASS_NAME,
          HIGHLIGHT_BOTTOM_CLASS_NAME,
        ]),
      );
    });

    it('highlights the line number gutter alongside the code line', () => {
      const gutter = wrapper.find('#L2').element.closest('.diff-line-num');
      expect(gutter.classList).toContain(HIGHLIGHT_CLASS_NAME);
    });

    it('switches highlighting when another line is selected', async () => {
      const currentlyHighlighted = wrapper.find('#LC2');
      const hash = '#LC3';
      const linetoBeHighlighted = wrapper.find(hash);

      expect(wrapper.vm.highlightedLines).toContain(currentlyHighlighted.element);

      wrapper.vm.scrollToLine(hash);

      await nextTick();
      expect(wrapper.vm.highlightedLines).toContain(linetoBeHighlighted.element);
      expect(currentlyHighlighted.classes()).not.toContain(HIGHLIGHT_CLASS_NAME);
      expect(linetoBeHighlighted.classes()).toContain(HIGHLIGHT_CLASS_NAME);
    });
  });
});
