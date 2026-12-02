import { h } from 'preact';
import { render, waitFor, fireEvent, within } from '@testing-library/preact';
import { MockExamInterface } from '../MockExamInterface';
import { setMockExamTranslations } from './utilities/translations';
import '@testing-library/jest-dom';

// The http utility is the only network dependency; stub it so the component
// can load its (in-memory) exam data without touching the network.
jest.mock('@utilities/http', () => ({
  request: jest.fn(),
}));

// Child components are exercised elsewhere; render them as no-ops so this spec
// stays focused on the submit/fullscreen flow.
jest.mock('../components/ExamTimer', () => ({ ExamTimer: () => null }));
jest.mock('../components/QuestionDisplay', () => ({ QuestionDisplay: () => null }));
jest.mock('../components/QuestionPalette', () => ({ QuestionPalette: () => null }));
jest.mock('../components/ExamCalculator', () => ({ ExamCalculator: () => null }));
jest.mock('../components/ExamScratchpad', () => ({ ExamScratchpad: () => null }));

import { request } from '@utilities/http';

const examPayload = {
  template: {
    title: 'Sample Exam',
    duration_minutes: 30,
    marks_per_correct: 4,
    negative_marks_per_wrong: 1,
    has_calculator: false,
    has_scratchpad: false,
  },
  time_remaining_seconds: 1800,
  responses: {},
  questions: [
    { id: 1, body: 'Q1', options: [], correct_option_key: 'a' },
    { id: 2, body: 'Q2', options: [], correct_option_key: 'b' },
  ],
};

// The exam interface renders straight into the toolbar once data loads; there is
// no intro screen. The toolbar "Submit" button opens the confirmation modal.
const openSubmitModal = (getByText) => {
  fireEvent.click(getByText('Submit'));
};

describe('<MockExamInterface />', () => {
  let requestFullscreenMock;

  beforeAll(() => {
    setMockExamTranslations({
      exam: {
        submit: 'Submit',
        waiting: { one: '%{count} answer waiting', other: '%{count} answers waiting' },
        sync: { saved: 'Saved', not_saved: 'Not saved yet · %{waiting}' },
        submit_dialog: { title: 'Submit exam?', cancel: 'Cancel' },
      },
    });
  });

  beforeEach(() => {
    // jsdom does not implement matchMedia; default to desktop viewport.
    window.matchMedia = jest.fn().mockImplementation(() => ({
      matches: false,
      addEventListener: jest.fn(),
      removeEventListener: jest.fn(),
    }));

    request.mockResolvedValue({ ok: true, status: 200, json: async () => examPayload });

    // Simulate Fullscreen API support.
    requestFullscreenMock = jest.fn().mockResolvedValue(undefined);
    document.documentElement.requestFullscreen = requestFullscreenMock;
    document.exitFullscreen = jest.fn().mockResolvedValue(undefined);
    Object.defineProperty(document, 'fullscreenElement', {
      configurable: true,
      writable: true,
      value: null,
    });

    jest.spyOn(window, 'confirm').mockReturnValue(true);
  });

  afterEach(() => {
    jest.clearAllMocks();
    localStorage.clear();
  });

  it('shows a custom confirmation modal instead of window.confirm on submit', async () => {
    const { getByText } = render(
      <MockExamInterface slug="sample" attemptId={42} />,
    );
    await waitFor(() => getByText('Sample Exam'));

    openSubmitModal(getByText);

    // Native confirm must NOT be used (it forces fullscreen exit).
    expect(window.confirm).not.toHaveBeenCalled();
    // The in-DOM modal should appear instead.
    expect(getByText('Submit exam?')).toBeInTheDocument();
  });

  it('re-enters fullscreen when the user cancels the submit confirmation', async () => {
    const { getByText } = render(
      <MockExamInterface slug="sample" attemptId={42} />,
    );
    await waitFor(() => getByText('Sample Exam'));

    // Enter fullscreen before opening the dialog so the prior state is captured.
    document.fullscreenElement = document.documentElement;
    openSubmitModal(getByText);

    // The native dialog would have exited fullscreen; simulate that.
    document.fullscreenElement = null;
    requestFullscreenMock.mockClear();

    fireEvent.click(getByText('Cancel'));

    // Cancel must restore fullscreen from within the click handler.
    expect(requestFullscreenMock).toHaveBeenCalledTimes(1);
    expect(getByText('Submit')).toBeInTheDocument();
  });

  it('does not request fullscreen on cancel when the exam was windowed', async () => {
    const { getByText } = render(
      <MockExamInterface slug="sample" attemptId={42} />,
    );
    await waitFor(() => getByText('Sample Exam'));

    // Windowed: fullscreenElement stays null when the dialog opens.
    openSubmitModal(getByText);
    requestFullscreenMock.mockClear();

    fireEvent.click(getByText('Cancel'));

    expect(requestFullscreenMock).not.toHaveBeenCalled();
  });

  it('submits the attempt when the user confirms', async () => {
    delete window.location;
    window.location = { href: '', replace: jest.fn() };
    request.mockResolvedValueOnce({ ok: true, status: 200, json: async () => examPayload });
    request.mockResolvedValue({
      ok: true,
      status: 200,
      json: async () => ({ redirect_to: '/results/42' }),
    });

    const { getByText, getByRole } = render(
      <MockExamInterface slug="sample" attemptId={42} />,
    );
    await waitFor(() => getByText('Sample Exam'));

    openSubmitModal(getByText);
    // Both the toolbar and the modal expose a "Submit" control; click the one
    // inside the confirmation dialog.
    fireEvent.click(within(getByRole('dialog')).getByText('Submit'));

    await waitFor(() =>
      expect(request).toHaveBeenCalledWith(
        '/mock_exams/sample/attempts/42/submit',
        expect.objectContaining({ method: 'PATCH' }),
      ),
    );
  });

  it('keeps an answer when the server fails and sends it again', async () => {
    request.mockResolvedValueOnce({ ok: true, status: 200, json: async () => examPayload });
    request.mockResolvedValue({ ok: false, status: 500, json: async () => ({}) });

    const { getByText } = render(<MockExamInterface slug="sample" attemptId={42} />);
    await waitFor(() => getByText('Sample Exam'));

    await waitFor(() => expect(getByText(/Not saved yet · 1 answer waiting/)).toBeInTheDocument());
    expect(JSON.parse(localStorage.getItem('mock_exam_pending_42'))).toHaveProperty('1');
  });
});
