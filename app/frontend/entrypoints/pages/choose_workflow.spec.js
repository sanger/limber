describe('choose_workflow submission form project fields', () => {
  const waitForCondition = async (predicate, timeoutMs = 1000, intervalMs = 10) => {
    const start = Date.now()

    while (Date.now() - start < timeoutMs) {
      if (predicate()) return
      await new Promise((resolve) => setTimeout(resolve, intervalMs))
    }

    throw new Error('Timed out waiting for async workflow update')
  }

  beforeEach(() => {
    document.body.innerHTML = `
      <div id="choose_workflow_card">
        <input id="project_cost_code_global" type="text" />
        <div id="project_search_result"></div>
        <div id="submission_forms">
          <form>
            <input type="hidden" class="project-cost-code-hidden" />
            <input type="hidden" class="supplied-project-uuid-hidden" />
          </form>
        </div>
      </div>
    `
  })

  afterEach(() => {
    vi.unstubAllGlobals()
  })

  it('sets hidden project fields when the form is submitted', async () => {
    vi.resetModules()

    const projectInput = document.getElementById('project_cost_code_global')
    const resultDiv = document.getElementById('project_search_result')
    const form = document.querySelector('#submission_forms form')
    const hiddenProjectCode = form.querySelector('.project-cost-code-hidden')
    const hiddenProjectUuid = form.querySelector('.supplied-project-uuid-hidden')

    vi.stubGlobal(
      'fetch',
      vi.fn().mockResolvedValue({
        ok: true,
        json: vi.fn().mockResolvedValue({
          found: true,
          project: { uuid: 'project-uuid-123', name: 'Example Project' },
        }),
      }),
    )

    await import('./choose_workflow.js')

    projectInput.value = '12345'
    projectInput.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }))
    await waitForCondition(() => resultDiv.textContent === 'Project found: Example Project')

    form.dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }))

    expect(hiddenProjectCode.value).toBe('12345')
    expect(hiddenProjectUuid.value).toBe('project-uuid-123')
  })

  it('validates and submits the form when project is entered without pressing enter first', async () => {
    vi.resetModules()

    const projectInput = document.getElementById('project_cost_code_global')
    const resultDiv = document.getElementById('project_search_result')
    const form = document.querySelector('#submission_forms form')
    const hiddenProjectCode = form.querySelector('.project-cost-code-hidden')
    const hiddenProjectUuid = form.querySelector('.supplied-project-uuid-hidden')

    form.submit = vi.fn()

    vi.stubGlobal(
      'fetch',
      vi.fn().mockResolvedValue({
        ok: true,
        json: vi.fn().mockResolvedValue({
          found: true,
          project: { uuid: 'project-uuid-456', name: 'Validated Project' },
        }),
      }),
    )

    await import('./choose_workflow.js')

    projectInput.value = '67890'
    form.dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }))

    await waitForCondition(() => resultDiv.textContent === 'Project found: Validated Project')
    await waitForCondition(() => form.submit.mock.calls.length === 1)

    expect(hiddenProjectCode.value).toBe('67890')
    expect(hiddenProjectUuid.value).toBe('project-uuid-456')
  })

  it('sets project uuid hidden field to empty string when no project is found', async () => {
    vi.resetModules()

    const projectInput = document.getElementById('project_cost_code_global')
    const resultDiv = document.getElementById('project_search_result')
    const form = document.querySelector('#submission_forms form')
    const hiddenProjectCode = form.querySelector('.project-cost-code-hidden')
    const hiddenProjectUuid = form.querySelector('.supplied-project-uuid-hidden')

    vi.stubGlobal(
      'fetch',
      vi.fn().mockResolvedValue({
        ok: false,
        json: vi.fn().mockResolvedValue({
          found: false,
          error: 'Project not found',
        }),
      }),
    )

    await import('./choose_workflow.js')

    projectInput.value = '99999'
    projectInput.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }))
    await waitForCondition(() => resultDiv.textContent === 'Project not found')

    form.dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }))

    expect(hiddenProjectCode.value).toBe('')
    expect(hiddenProjectUuid.value).toBe('')
  })

  it('shows an error and does not submit when project code is blank', async () => {
    vi.resetModules()

    const projectInput = document.getElementById('project_cost_code_global')
    const resultDiv = document.getElementById('project_search_result')
    const form = document.querySelector('#submission_forms form')

    form.submit = vi.fn()

    await import('./choose_workflow.js')

    projectInput.value = '   '
    form.dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }))

    expect(resultDiv.textContent).toContain('Project / Cost Code is required')
    expect(projectInput.classList.contains('is-invalid')).toBe(true)
    expect(form.submit).not.toHaveBeenCalled()
  })

  it('shows an error when the project is inactive', async () => {
    vi.resetModules()

    const projectInput = document.getElementById('project_cost_code_global')
    const resultDiv = document.getElementById('project_search_result')
    const form = document.querySelector('#submission_forms form')
    const hiddenProjectCode = form.querySelector('.project-cost-code-hidden')
    const hiddenProjectUuid = form.querySelector('.supplied-project-uuid-hidden')

    form.submit = vi.fn()

    vi.stubGlobal(
      'fetch',
      vi.fn().mockResolvedValue({
        ok: true,
        json: vi.fn().mockResolvedValue({
          found: true,
          project: { uuid: 'project-uuid-789', name: 'Dormant Project', state: 'inactive' },
        }),
      }),
    )

    await import('./choose_workflow.js')

    projectInput.value = 'INACTIVE123'
    form.dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }))

    await waitForCondition(() => resultDiv.textContent.includes('Project "Dormant Project" is inactive'))

    expect(projectInput.classList.contains('is-invalid')).toBe(true)
    expect(hiddenProjectCode.value).toBe('')
    expect(hiddenProjectUuid.value).toBe('')
    expect(form.submit).not.toHaveBeenCalled()
  })

  describe('with a shared primer panel', () => {
    beforeEach(() => {
      vi.resetModules()
      const wrapper = document.getElementById('submission_forms')
      wrapper.insertAdjacentHTML(
        'beforebegin',
        `<select id="primer_panel_name_global" required>
          <option value="">Choose a primer panel</option>
          <option value="Example panel">Example panel</option>
        </select>`,
      )
      wrapper.firstElementChild.insertAdjacentHTML(
        'beforeend',
        '<input type="hidden" class="primer-panel-name-hidden" />',
      )
      wrapper.appendChild(wrapper.firstElementChild.cloneNode(true))
    })

    it('passes the shared selection to the submitted workflow after project lookup', async () => {
      const [firstForm, secondForm] = document.querySelectorAll('#submission_forms form')
      secondForm.submit = vi.fn()
      vi.stubGlobal(
        'fetch',
        vi.fn().mockResolvedValue({
          ok: true,
          json: vi.fn().mockResolvedValue({ found: true, project: { uuid: 'project-uuid-123' } }),
        }),
      )

      await import('./choose_workflow.js')

      document.getElementById('primer_panel_name_global').value = 'Example panel'
      document.getElementById('project_cost_code_global').value = '12345'
      secondForm.dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }))

      await waitForCondition(() => secondForm.submit.mock.calls.length === 1)
      expect(secondForm.querySelector('.primer-panel-name-hidden').value).toBe('Example panel')
      expect(secondForm.querySelector('.supplied-project-uuid-hidden').value).toBe('project-uuid-123')
      expect(firstForm.querySelector('.primer-panel-name-hidden').value).toBe('')
    })

    it('prevents submission and project lookup when no panel is selected', async () => {
      const form = document.querySelector('#submission_forms form')
      vi.stubGlobal('fetch', vi.fn())
      document.getElementById('project_cost_code_global').value = '12345'

      await import('./choose_workflow.js')

      const event = new Event('submit', { bubbles: true, cancelable: true })
      form.dispatchEvent(event)

      expect(event.defaultPrevented).toBe(true)
      expect(fetch).not.toHaveBeenCalled()
    })
  })

  describe('with a shared flowcell type', () => {
    beforeEach(() => {
      vi.resetModules()
      const wrapper = document.getElementById('submission_forms')
      wrapper.insertAdjacentHTML(
        'beforebegin',
        `<select id="requested_flowcell_type_global" required>
            <option value="">Choose a flowcell type</option>
            <option value="LO">LO</option>
            <option value="MO">MO</option>
            <option value="HO">HO</option>
          </select>`,
      )
      wrapper.firstElementChild.insertAdjacentHTML(
        'beforeend',
        '<input type="hidden" class="requested-flowcell-type-hidden" />',
      )
      wrapper.appendChild(wrapper.firstElementChild.cloneNode(true))
    })

    it('passes the chosen flowcell to the submitted workflow after project lookup', async () => {
      const [firstForm, secondForm] = document.querySelectorAll('#submission_forms form')
      secondForm.submit = vi.fn()
      vi.stubGlobal(
        'fetch',
        vi.fn().mockResolvedValue({
          ok: true,
          json: vi.fn().mockResolvedValue({ found: true, project: { uuid: 'project-uuid-123' } }),
        }),
      )

      await import('./choose_workflow.js')

      document.getElementById('requested_flowcell_type_global').value = 'MO'
      document.getElementById('project_cost_code_global').value = '12345'
      secondForm.dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }))

      await waitForCondition(() => secondForm.submit.mock.calls.length === 1)
      expect(secondForm.querySelector('.requested-flowcell-type-hidden').value).toBe('MO')
      expect(firstForm.querySelector('.requested-flowcell-type-hidden').value).toBe('')
    })

    it('passes both shared selections when project lookup is asynchronous', async () => {
      const wrapper = document.getElementById('submission_forms')
      wrapper.insertAdjacentHTML(
        'beforebegin',
        `<select id="primer_panel_name_global" required>
          <option value="">Choose a primer panel</option>
          <option value="Panel">Panel</option>
        </select>`,
      )
      const form = wrapper.firstElementChild
      form.insertAdjacentHTML('beforeend', '<input type="hidden" class="primer-panel-name-hidden" />')
      form.submit = vi.fn()
      vi.stubGlobal(
        'fetch',
        vi.fn().mockResolvedValue({
          ok: true,
          json: vi.fn().mockResolvedValue({ found: true, project: { uuid: 'project-uuid-123' } }),
        }),
      )

      await import('./choose_workflow.js')

      document.getElementById('primer_panel_name_global').value = 'Panel'
      document.getElementById('requested_flowcell_type_global').value = 'HO'
      document.getElementById('project_cost_code_global').value = '12345'
      form.dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }))

      await waitForCondition(() => form.submit.mock.calls.length === 1)
      expect(form.querySelector('.primer-panel-name-hidden').value).toBe('Panel')
      expect(form.querySelector('.requested-flowcell-type-hidden').value).toBe('HO')
    })

    it('prevents submission and project lookup when no flowcell is selected', async () => {
      const form = document.querySelector('#submission_forms form')
      vi.stubGlobal('fetch', vi.fn())
      document.getElementById('project_cost_code_global').value = '12345'

      await import('./choose_workflow.js')

      const event = new Event('submit', { bubbles: true, cancelable: true })
      form.dispatchEvent(event)

      expect(event.defaultPrevented).toBe(true)
      expect(fetch).not.toHaveBeenCalled()
    })
  })
})
