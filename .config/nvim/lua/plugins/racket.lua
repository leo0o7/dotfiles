local function resolve_path(path, cwd)
	if path:sub(1, 1) == "/" then
		return path
	end

	return vim.fs.joinpath(cwd, path)
end

local function test_locations(output, cwd)
	local items = {}
	local failure_message = "check-expect failed"

	for line in vim.gsplit(output, "\n", true) do
		local actual = line:match("Actual value%s+(.+)$")
		if actual then
			failure_message = "check-expect failed: " .. vim.trim(actual)
		end

		local file, lnum, col, message = line:match("^(.+):(%d+):(%d+):%s*(.*)$")
		if file then
			items[#items + 1] = {
				filename = resolve_path(vim.trim(file), cwd),
				lnum = tonumber(lnum),
				col = tonumber(col) + 1,
				text = message ~= "" and message or "Racket error",
				type = "E",
			}
		else
			file, lnum, col = line:match("^in%s+(.+), line%s+(%d+), column%s+(%d+)%s*$")
			if file then
				items[#items + 1] = {
					filename = resolve_path(vim.trim(file), cwd),
					lnum = tonumber(lnum),
					col = tonumber(col) + 1,
					text = failure_message,
					type = "E",
				}
				failure_message = "check-expect failed"
			end
		end
	end

	return items
end

local function run_tests(bufnr)
	local filename = vim.api.nvim_buf_get_name(bufnr)
	if filename == "" then
		vim.notify("Save the Racket buffer before running tests", vim.log.levels.WARN, { title = "Racket tests" })
		return
	end

	if vim.bo[bufnr].modified then
		vim.api.nvim_buf_call(bufnr, function()
			vim.cmd("update")
		end)
	end

	local cwd = vim.fs.dirname(filename)
	vim.system({ "raco", "test", "--quiet", filename }, { cwd = cwd, text = true }, function(result)
		vim.schedule(function()
			local output = result.stdout or ""
			if result.stderr and result.stderr ~= "" then
				output = output .. "\n" .. result.stderr
			end
			output = vim.trim(output)

			local items = test_locations(output, cwd)
			vim.fn.setqflist({}, " ", {
				title = "Racket tests: " .. vim.fs.basename(filename),
				items = items,
			})

			local failed = result.code ~= 0 or output:find("Check failures:", 1, true) ~= nil or #items > 0
			if #items > 0 then
				vim.cmd("copen")
			end

			if output == "" then
				output = failed and "Racket tests failed" or "All Racket tests passed"
			end
			vim.notify(output, failed and vim.log.levels.ERROR or vim.log.levels.INFO, { title = "Racket tests" })
		end)
	end)
end

local group = vim.api.nvim_create_augroup("racket_tools", { clear = true })
vim.api.nvim_create_autocmd("FileType", {
	group = group,
	pattern = "racket",
	callback = function(event)
		vim.api.nvim_buf_create_user_command(event.buf, "RacketTest", function()
			run_tests(event.buf)
		end, { desc = "Run Racket check-expect tests", force = true })
		vim.keymap.set("n", "<leader>ct", function()
			run_tests(event.buf)
		end, { buffer = event.buf, desc = "Run Racket tests" })
	end,
})

return {
	{
		"stevearc/conform.nvim",
		optional = true,
		opts = function(_, opts)
			opts.formatters_by_ft.racket = { "raco_fmt" }
			opts.formatters.raco_fmt = {
				command = "raco",
				args = { "fmt", "-i", "$FILENAME" },
				stdin = false,
			}
		end,
	},
}
