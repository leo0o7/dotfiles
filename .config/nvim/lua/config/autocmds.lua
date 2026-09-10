vim.api.nvim_create_autocmd("FileType", {
	pattern = "php",
	callback = function()
		vim.opt_local.tabstop = 4
		vim.opt_local.shiftwidth = 4
		vim.opt_local.expandtab = true
	end,
})

-- Arduino CLI records generated .ino.cpp files, so add clangd entries for the real sketch files.
local function path_join(...)
	return vim.fs.joinpath(...)
end

local function is_file(path)
	return vim.uv.fs_stat(path) ~= nil
end

local function project_root(bufnr)
	local name = vim.api.nvim_buf_get_name(bufnr)
	if name == "" then
		return nil
	end

	return vim.fs.root(bufnr, { "sketch.yaml" }) or vim.fs.dirname(name)
end

local function ino_files(root, bufnr)
	local files, seen = {}, {}

	local function add(path)
		path = vim.fs.normalize(path)
		if path:match("%.ino$") and not seen[path] then
			seen[path] = true
			files[#files + 1] = path
		end
	end

	local ok, entries = pcall(vim.fs.dir, root)
	if ok then
		for name, kind in entries do
			if kind == "file" then
				add(path_join(root, name))
			end
		end
	end

	add(vim.api.nvim_buf_get_name(bufnr))
	return files
end

local function read_database(path)
	local ok, lines = pcall(vim.fn.readfile, path)
	if not ok then
		return nil, lines
	end

	local decoded, database = pcall(vim.json.decode, table.concat(lines, "\n"))
	if not decoded or type(database) ~= "table" then
		return nil, "invalid JSON"
	end

	return database
end

local function has_pair(arguments, flag, value)
	for index, argument in ipairs(arguments) do
		if argument == flag and arguments[index + 1] == value then
			return true
		end
	end
	return false
end

local function alias_entry(entry, generated_file, ino_file)
	local alias = vim.deepcopy(entry)
	alias.file = ino_file

	if type(alias.arguments) == "table" then
		alias.arguments = vim.tbl_map(function(argument)
			return argument == generated_file and ino_file or argument
		end, alias.arguments)

		if not has_pair(alias.arguments, "-x", "c++") then
			table.insert(alias.arguments, 2, "-x")
			table.insert(alias.arguments, 3, "c++")
		end
		if not has_pair(alias.arguments, "-include", "Arduino.h") then
			table.insert(alias.arguments, 2, "-include")
			table.insert(alias.arguments, 3, "Arduino.h")
		end
	elseif type(alias.command) == "string" then
		alias.command = alias.command:gsub(vim.pesc(generated_file), function()
			return ino_file
		end)
		local compiler, rest = alias.command:match("^(%S+)(.*)$")
		if compiler then
			alias.command = compiler .. " -x c++ -include Arduino.h" .. rest
		end
	else
		return nil
	end

	return alias
end

local function adapt_database(input, output, root, bufnr)
	local database, error_message = read_database(input)
	if not database then
		return nil, error_message
	end

	local generated_entry, generated_file
	for _, entry in ipairs(database) do
		if type(entry.file) == "string" and entry.file:match("%.ino%.cpp$") then
			generated_entry = entry
			generated_file = vim.fs.normalize(entry.file)
			break
		end
	end

	if not generated_entry then
		return nil, "Arduino CLI did not produce an .ino compilation entry"
	end

	local existing = {}
	for _, entry in ipairs(database) do
		if type(entry.file) == "string" then
			existing[vim.fs.normalize(entry.file)] = true
		end
	end

	local changed = false
	for _, ino_file in ipairs(ino_files(root, bufnr)) do
		if not existing[ino_file] then
			local alias = alias_entry(generated_entry, generated_file, ino_file)
			if alias then
				database[#database + 1] = alias
				changed = true
			end
		end
	end

	if not changed then
		return true, false
	end

	local ok, result = pcall(vim.fn.writefile, { vim.json.encode(database) }, output)
	if not ok or result ~= 0 then
		return nil, "could not write " .. output
	end

	return true, true
end

local function restart_clangd()
	if vim.fn.exists(":LspRestart") == 2 then
		pcall(vim.cmd, "LspRestart clangd")
	end
end

local function prepare_arduino_database(bufnr)
	local root = project_root(bufnr)
	if not root then
		return
	end

	local output = path_join(root, "compile_commands.json")
	local input = output
	if not is_file(input) then
		input = path_join(root, "build", "compile_commands.json")
		if not is_file(input) then
			return
		end
	end

	local ok, changed_or_error = adapt_database(input, output, root, bufnr)
	if not ok then
		vim.notify("Arduino compile database: " .. changed_or_error, vim.log.levels.WARN)
	elseif changed_or_error then
		restart_clangd()
	end
end

local function generate_arduino_database(bufnr, fqbn)
	if vim.fn.executable("arduino-cli") == 0 then
		vim.notify("arduino-cli was not found in PATH", vim.log.levels.ERROR)
		return
	end

	local root = project_root(bufnr)
	if not root then
		vim.notify("Open an Arduino .ino file before generating its compile database", vim.log.levels.WARN)
		return
	end

	local build = path_join(root, "build")
	local command = {
		"arduino-cli",
		"compile",
		"--only-compilation-database",
		"--build-path",
		build,
	}
	if fqbn and fqbn ~= "" then
		vim.list_extend(command, { "--fqbn", fqbn })
	end
	command[#command + 1] = root

	vim.notify("Generating Arduino compile database...")
	vim.system(command, { cwd = root, text = true }, function(result)
		vim.schedule(function()
			if result.code ~= 0 then
				local output = (result.stderr or "") ~= "" and result.stderr or result.stdout
				vim.notify("arduino-cli compile failed:\n" .. output, vim.log.levels.ERROR)
				return
			end

			local input = path_join(build, "compile_commands.json")
			local output = path_join(root, "compile_commands.json")
			local ok, changed_or_error = adapt_database(input, output, root, bufnr)
			if not ok then
				vim.notify("Arduino compile database: " .. changed_or_error, vim.log.levels.ERROR)
				return
			end

			vim.notify("Arduino compile database ready: " .. output)
			if changed_or_error then
				restart_clangd()
			end
		end)
	end)
end

vim.api.nvim_create_user_command("ArduinoCompileCommands", function(opts)
	generate_arduino_database(vim.api.nvim_get_current_buf(), opts.args)
end, {
	desc = "Generate clangd compile_commands.json with Arduino CLI",
	nargs = "?",
})

local arduino_group = vim.api.nvim_create_augroup("arduino_compile_commands", { clear = true })
vim.api.nvim_create_autocmd({ "BufReadPost", "BufNewFile" }, {
	group = arduino_group,
	pattern = "*.ino",
	callback = function(event)
		vim.schedule(function()
			if vim.api.nvim_buf_is_valid(event.buf) then
				prepare_arduino_database(event.buf)
			end
		end)
	end,
})
