classdef SiteConfig
    %% SITECONFIG finds site-specific files that are kept outside this repository:  tables and
    %  identifiers that name subjects, sessions or acquisition files.  None of them belongs in
    %  a tracked file.
    %
    %  The site configuration is one folder, named by the environment variable
    %  MLSIEMENS_SITE_CONFIG; if that is unset, ~/.mlsiemens.  It may hold:
    %      crosscal_phantoms.csv   the cross-calibration phantom table read by
    %                              BrainMoCoBuilder.read_crosscal_manifest(); its columns are
    %                              shown by data/crosscal_phantoms.example.csv
    %      examples.csv            two columns, key and value; the identifiers that tests and
    %                              utilities refer to by key, e.g., id("sub_01"); a value may
    %                              hold several items separated by ";"
    %
    %  Three outcomes are kept apart:  has() says whether a file is present, without error;
    %  file(), id() and ids() return what was asked for, or fail with
    %  "mlsiemens:SiteConfigNotFound" (no such file) or "mlsiemens:SiteConfigKeyNotFound"
    %  (file present, key absent).  Nothing here returns an empty value for a missing one.

    properties (Constant)
        ENV = "MLSIEMENS_SITE_CONFIG"
        EXAMPLES = "examples.csv"
    end

    methods (Static)
        function pth = folder()
            %% the site-configuration folder; it need not exist

            pth = string(getenv(mlsiemens.SiteConfig.ENV));
            if strlength(pth) == 0
                if ispc
                    home = string(getenv("USERPROFILE"));
                else
                    home = string(getenv("HOME"));
                end
                pth = fullfile(home, ".mlsiemens");
            end
        end

        function tf = has(name)
            %% is file <name> present in the site configuration?

            arguments
                name {mustBeTextScalar}
            end
            tf = isfile(fullfile(mlsiemens.SiteConfig.folder(), name));
        end

        function fqfn = file(name)
            %% fully qualified name of file <name> of the site configuration; an error if absent

            arguments
                name {mustBeTextScalar}
            end
            fqfn = fullfile(mlsiemens.SiteConfig.folder(), name);
            if ~isfile(fqfn)
                error("mlsiemens:SiteConfigNotFound", ...
                    "%s is not in the site configuration folder %s.  That folder is named by " + ...
                    "the environment variable %s (default ~/.mlsiemens) and is kept outside " + ...
                    "the repository; see help mlsiemens.SiteConfig.", ...
                    name, mlsiemens.SiteConfig.folder(), mlsiemens.SiteConfig.ENV)
            end
        end

        function v = id(key)
            %% the value of <key> in examples.csv, as a string scalar

            arguments
                key {mustBeTextScalar}
            end
            fqfn = mlsiemens.SiteConfig.file(mlsiemens.SiteConfig.EXAMPLES);
            opts = delimitedTextImportOptions(NumVariables=2, Delimiter=",", DataLines=2, ...
                VariableNames=["key", "value"], VariableTypes=["string", "string"]);
            T = readtable(fqfn, opts);
            hit = strip(T.key) == string(key);
            if nnz(hit) ~= 1
                error("mlsiemens:SiteConfigKeyNotFound", ...
                    "%s has %i rows for key ""%s""; exactly one is needed.", fqfn, nnz(hit), key)
            end
            v = strip(T.value(hit));
            if ismissing(v) || strlength(v) == 0
                error("mlsiemens:SiteConfigKeyNotFound", "%s has no value for key ""%s"".", fqfn, key)
            end
        end

        function v = ids(key)
            %% the items of <key> in examples.csv, split on ";", as a string row

            arguments
                key {mustBeTextScalar}
            end
            v = strip(split(mlsiemens.SiteConfig.id(key), ";"))';
        end
    end
end
