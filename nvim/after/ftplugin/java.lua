local status, jdtls = pcall(require, "jdtls")
if not status then
    return
end

local function is_linux_os()
    return vim.loop.os_uname().sysname == "Linux"
end

local function format_code()
    local bufnr = vim.api.nvim_get_current_buf()
    local filename = vim.api.nvim_buf_get_name(bufnr)
    local filetype = vim.bo[bufnr].filetype

    -- Save cursor position
    local cursor_pos = vim.api.nvim_win_get_cursor(0)

    if filetype == "java" or filename:match("%.java$") then
        if filename == "" then
            print("Save the file first before formatting Java")
            return
        end
        local idea_cmd = "idea format -allowDefaults " .. vim.fn.shellescape(filename)
        local idea_result = vim.fn.system(idea_cmd)

        if vim.v.shell_error == 0 then
            vim.api.nvim_win_set_cursor(0, cursor_pos)
            print("Formatted with intellij")
            print(vim.inspect(idea_result))
            return
        else
            print(vim.inspect(idea_result))
            print("intellij formatter not installed")
            return
        end
    end
    print("No formatter available for " .. filetype)
end

vim.api.nvim_create_user_command("JdtFormat", format_code, {
    desc = "Format current file",
})

local HOME = vim.fn.expand("~")
local ROOT_DIR = require("jdtls.setup").find_root({
    'mvnw', 'gradlew', 'settings.gradle', 'settings.gradle.kts',
    'pom.xml', 'build.gradle', 'build.gradle.kts', 'build.xml', '.git',
}) or vim.fn.getcwd()
local CONFIG_DIR = is_linux_os() and "config_linux" or "config_mac"

-- Prefer JAVA_HOME, but also work when Java is only available on PATH. This
-- avoids embedding package-manager-specific paths for either macOS or Linux.
local function java_home_from_executable(java)
    if java == "" then
        return nil
    end
    local resolved = vim.fn.resolve(java)
    local home = vim.fn.fnamemodify(resolved, ":h:h")
    if home:match("/Contents/Home$") then
        return home
    end
    return vim.fn.isdirectory(home) == 1 and home or nil
end

-- The installed JDTLS snapshot (1.65.0) runs on Java 27. Prefer an explicit
-- JDTLS_JAVA_HOME, then JAVA_HOME, then the newest installed /usr/lib/jvm JDK
-- (the shell's PATH may intentionally select an older JDK for project builds).
local function jdtls_java_home()
    for _, candidate in ipairs({ os.getenv("JDTLS_JAVA_HOME"), os.getenv("JAVA_HOME") }) do
        if candidate and candidate ~= "" and vim.fn.isdirectory(candidate) == 1 then
            return candidate
        end
    end

    -- Match both Arch (java-27-openjdk) and Debian/Ubuntu (java-27-openjdk-1.y.z) naming.
    local jvm_dirs = vim.fn.glob("/usr/lib/jvm/java-*", true, true)
    table.sort(jvm_dirs, function(a, b)
        local av = tonumber(a:match("java%-(%d+)") or "0")
        local bv = tonumber(b:match("java%-(%d+)") or "0")
        return av > bv
    end)
    for _, candidate in ipairs(jvm_dirs) do
        if vim.fn.executable(candidate .. "/bin/java") == 1 then
            return candidate
        end
    end

    return java_home_from_executable(vim.fn.exepath("java")) or ""
end

local DEFAULT_JDK_PATH = jdtls_java_home()

-- Derive a JDK's major version: prefer the directory name (java-27-openjdk),
-- else ask the JVM itself.
local function jdk_major_version(path)
    local from_dir = tonumber(path:match("java%-(%d+)"))
    if from_dir then
        return from_dir
    end
    local out = vim.fn.system({ path .. "/bin/java", "-version" })
    return tonumber(out:match('version "?(%d+)'))
end

-- Register every installed JDK (plus any JAVA<N>_HOME overrides, e.g.
-- JAVA26_HOME for Helidon projects that build at <version.java>26) as a jdtls
-- runtime, named after the JDK's actual version so name and path can't drift.
local function java_runtimes()
    local runtimes, seen = {}, {}
    local function add(path)
        if path == nil or path == "" or vim.fn.isdirectory(path) ~= 1 then
            return
        end
        local major = jdk_major_version(path)
        if not major or seen[major] then
            return
        end
        seen[major] = true
        table.insert(runtimes, { name = "JavaSE-" .. major, path = path })
    end

    for _, dir in ipairs(vim.fn.glob("/usr/lib/jvm/java-*", true, true)) do
        if vim.fn.isdirectory(dir .. "/bin") == 1 then
            add(dir)
        end
    end
    add(DEFAULT_JDK_PATH)
    for name, value in pairs(vim.fn.environ()) do
        if name:match("^JAVA%d+_HOME$") then
            add(value)
        end
    end

    table.sort(runtimes, function(a, b)
        return a.name < b.name
    end)
    return runtimes
end

local JDTLS_PATH = HOME .. "/.local/share/language.servers/java/jdtls"
local JDTLS_LAUNCHER_PATH = vim.fn.glob(JDTLS_PATH .. "/plugins/org.eclipse.equinox.launcher_*.jar", true, false)
local JDTLS_DEPENDENCIES_DIR = HOME .. "/.dotfiles/nvim/jdtls_dependencies"

if JDTLS_LAUNCHER_PATH == "" then
    vim.notify("jdtls launcher not found under " .. JDTLS_PATH, vim.log.levels.ERROR)
    return
end

local function retrieve_supplementary_dependecies()
    local dependency_bundle = {}
    local dep_jars = vim.fn.glob(JDTLS_DEPENDENCIES_DIR .. "/bundles/*.jar", true)
    if dep_jars ~= "" then
        for _, jar in ipairs(vim.split(dep_jars, "\n")) do
            -- The test *runner* jar is a plain fat jar, not an OSGi bundle;
            -- passing it here makes jdtls log "Failed to load extension
            -- bundles" on every start.
            if jar ~= "" and vim.fn.filereadable(jar) == 1
                and not jar:match("test%.runner%-jar%-with%-dependencies") then
                table.insert(dependency_bundle, jar)
            end
        end
    end
    return dependency_bundle
end

local capabilities = require('blink.cmp').get_lsp_capabilities()
local extendedClientCapabilities = require("jdtls").extendedClientCapabilities
extendedClientCapabilities.resolveAdditionalTextEditsSupport = true


local JDTLS_JAVA_PATH = (DEFAULT_JDK_PATH ~= "" and DEFAULT_JDK_PATH .. "/bin/java")
    or vim.fn.exepath("java")

local config = {
    cmd = {
        JDTLS_JAVA_PATH,
        "-Declipse.application=org.eclipse.jdt.ls.core.id1",
        "-Dosgi.bundles.defaultStartLevel=4",
        "-Declipse.product=org.eclipse.jdt.ls.core.product",
        "-Dlog.protocol=true",
        -- Do NOT set -Dlog.level here. No jdtls bundle reads this property, but
        -- Helidon's Maven build extensions do, via
        -- io.helidon.build.common.logging.LogLevel, whose only constants are
        -- DEBUG/VERBOSE/INFO/WARN/ERROR. "ALL" makes its static initializer
        -- throw, which kills every m2e lifecycle participant, so no module ever
        -- gets a Java nature or a .classpath.
        "-javaagent:" .. JDTLS_DEPENDENCIES_DIR .. "/lombok.jar",
        "-Xms1g",
        "-Xmx4g",
        "--add-modules=ALL-SYSTEM",
        "--add-opens",
        "java.base/java.util=ALL-UNNAMED",
        "--add-opens",
        "java.base/java.lang=ALL-UNNAMED",
        "-jar",
        JDTLS_LAUNCHER_PATH,
        "-configuration",
        JDTLS_PATH .. "/" .. CONFIG_DIR,

        "-data",
        HOME .. "/.cache/jdtls/workspace/" .. vim.fn.sha256(ROOT_DIR)

    },
    root_dir = ROOT_DIR,
    filetypes = { 'java' },
    settings = {
        java = {
            eclipse = {
                downloadSources = true,
            },
            configuration = {
                updateBuildConfiguration = "interactive",
                runtimes = java_runtimes()
            },
            maven = {
                downloadSources = true,
            },
            import = {
                -- Keep .project/.classpath/.settings/bin out of the source tree.
                -- Prevents the jaxrs-api (packaging=bundle) module from being copied
                -- into jaxrs-api/bin/ and re-imported as a duplicate project, which
                -- breaks "jakarta.ws.rs-api" resolution for examples/tck.
                generatesMetadataFilesAtProjectRoot = false,
                gradle = {
                    enabled = true,
                    wrapper = { enabled = true },
                    version = "9.1.0",
                    java = {
                        home = DEFAULT_JDK_PATH ~= "" and DEFAULT_JDK_PATH or nil,
                    },
                },
            },
            implementationCodeLens = {
                enabled = false,
            },
            referenceCodeLens = {
                enabled = false,
            },
            references = {
                includeDecompiledSources = true,
            },
            format = {
                enabled = false
            },
        }
    },
    completion = {
        favoriteStaticMembers = {
            "org.hamcrest.MatcherAssert.assertThat",
            "org.hamcrest.Matchers.*",
            "org.hamcrest.CoreMatchers.*",
            "org.kunit.jupiter.api.Assertions.*",
            "java.util.Objects.requireNonNull",
            "java.util.Objects.requireNonNullElse",
            "org.mockito.Mockito.*",
        }
    },
    contentProvider = { preferred = "fernflower" },
    extendedClientCapabilities = extendedClientCapabilities,
    sources = {
        organizeImports = {
            starThreshold = 9999,
            staticStarThreshold = 9999,
        },
    },
    codeGeneration = {
        toString = {
            template = "${object.className}{${member.name()}=${member.value}, ${otherMembers}}",
        },
        useBlocks = true,
    },
    flags = {
        allow_incremental_sync = true,
    },

    init_options = {
        bundles = retrieve_supplementary_dependecies(),
        extendedClientCapabilities = extendedClientCapabilities
    },
    capabilities = capabilities,
    on_attach = function(client, bufnr)
        if client.name == "jdtls" then
            require("jdtls").setup_dap({ hotcodereplace = "auto" })
            require("jdtls.dap").setup_dap_main_class_configs()
        end
    end
}
vim.keymap.set("n", "<leader>dc", jdtls.test_class)
vim.keymap.set("n", "<leader>dm", jdtls.test_nearest_method)

-- jdtls applies java.import.* while running the initial project import, which
-- finishes before workspace/didChangeConfiguration ever arrives. nvim-jdtls
-- doesn't forward config.settings into initializationOptions, so pass them
-- through explicitly -- otherwise generatesMetadataFilesAtProjectRoot and the
-- configured runtimes are ignored on the import that actually matters.
config.init_options.settings = config.settings

require('jdtls').start_or_attach(config)


local dap = require('dap')
dap.configurations.java = {
    {
        javaExec = JDTLS_JAVA_PATH,
        mainClass = "com.example.helloworld.DemoApplication",

        -- If using the JDK9+ module system, this needs to be extended
        -- `nvim-jdtls` would automatically populate this property
        modulePaths = {},
        name = "Launch Test",
        request = "launch",
        type = "java"
    },
}
