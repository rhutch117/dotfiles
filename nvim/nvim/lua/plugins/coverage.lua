-- Python: tests run in docker, so read a JSON report instead of `.coverage`.
--   pytest --cov --cov-report=json   (writes coverage.json next to coverage.xml)
-- The nearest coverage.json above the current file is used, so it works for
-- services nested inside a repo. Paths in the report are resolved relative to
-- the report's folder; absolute container paths (e.g. /app/src/x.py) are
-- matched by trimming leading folders until the file exists on the host.

--- Nearest coverage.json above the current buffer (or cwd).
local function find_report()
    local start = vim.fn.expand('%:p:h')
    if start == '' then
        start = vim.fn.getcwd()
    end
    return vim.fs.find('coverage.json', { upward = true, path = start })[1] or 'coverage.json'
end

--- Map a path from the report to a file on the host.
local function resolve(fname, base)
    if fname:sub(1, 1) ~= '/' then
        return vim.fs.normalize(base .. '/' .. fname)
    end
    if vim.uv.fs_stat(fname) then
        return fname
    end
    -- container path: drop leading folders until it exists under the report's folder
    local rest = fname:sub(2)
    while rest do
        local candidate = base .. '/' .. rest
        if vim.uv.fs_stat(candidate) then
            return candidate
        end
        rest = rest:match('^[^/]+/(.+)$')
    end
    return fname
end

--- Replacement for the plugin's Python loader: read coverage.json directly
--- (no `coverage` install needed) and make its paths absolute.
local function load_report(callback)
    local report = find_report()
    local fd = io.open(report, 'r')
    if not fd then
        vim.notify('No coverage.json found above ' .. vim.fn.expand('%:p:h'), vim.log.levels.INFO)
        return
    end
    local ok, data = pcall(vim.json.decode, fd:read('*a'))
    fd:close()
    if not ok or type(data) ~= 'table' or type(data.files) ~= 'table' then
        vim.notify('Could not parse ' .. report, vim.log.levels.ERROR)
        return
    end
    local base = vim.fs.dirname(vim.fn.fnamemodify(report, ':p'))
    local files = {}
    for fname, cov in pairs(data.files) do
        files[resolve(fname, base)] = cov
    end
    data.files = files
    callback(data)
end

return {
    {
        'andythigpen/nvim-coverage',
        version = '*',
        dependencies = { 'nvim-lua/plenary.nvim' },
        cmd = {
            'Coverage',
            'CoverageLoad',
            'CoverageShow',
            'CoverageHide',
            'CoverageToggle',
            'CoverageClear',
            'CoverageSummary',
        },
        keys = {
            { '<leader><leader>cc', '<cmd>Coverage<cr>', desc = 'Load and show coverage' },
            { '<leader><leader>ct', '<cmd>CoverageToggle<cr>', desc = 'Toggle coverage signs' },
            { '<leader><leader>cs', '<cmd>CoverageSummary<cr>', desc = 'Coverage summary' },
            { '<leader><leader>cx', '<cmd>CoverageClear<cr>', desc = 'Clear coverage' },
        },
        opts = {
            -- reload automatically whenever coverage_file changes (e.g. after re-running tests)
            auto_reload = true,
            commands = true,
            lang = {
                python = {
                    -- a function is re-evaluated on every load, so the watched file follows the current buffer
                    coverage_file = find_report,
                },
            },
            signs = {
                -- below gitsigns' default priority (6) so git changes stay visible
                covered = { hl = 'CoverageCovered', text = '▎', priority = 5 },
                uncovered = { hl = 'CoverageUncovered', text = '▎', priority = 5 },
                partial = { hl = 'CoveragePartial', text = '▎', priority = 5 },
            },
            summary = {
                min_coverage = 80.0,
            },
        },
        config = function(_, opts)
            require('coverage').setup(opts)
            require('coverage.languages.python').load = load_report
        end,
    },
}
