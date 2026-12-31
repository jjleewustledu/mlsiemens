function p = e7x_datasets(key)
%% E7X_DATASETS resolves a dataset key of the e7 exploration campaign (SPEC-E7X) to its
%  listmode folder, under the project folder named by the environment variable E7X_HOME,
%  by default D:\CCIR_01211.  key "log" returns the folder of run logs and measurements.
%
%  Human sessions are found by the name of their listmode folder (lm-co2, lm-oo2, lm-ho2,
%  lm-fdg), so that no session date is written here (requirement D-3).  The human subject
%  is the site configuration's "e7x_subject" (mlsiemens.SiteConfig), kept outside this
%  repository.

arguments
    key (1,1) string
end
home = string(getenv("E7X_HOME"));
if home == ""
    home = "D:\CCIR_01211";
end
src = fullfile(home, "sourcedata");
switch key
    case "log"
        p = fullfile(home, "derivatives", "e7x");
        return
    case "o15air"
        pattern = fullfile(src, "sub-phantomO15air", "ses-*", "lm");
    case "o15water"
        pattern = fullfile(src, "sub-phantomO15water", "ses-*", "lm");
    case "fdgwater"
        pattern = fullfile(src, "sub-phantomFDGwater", "ses-*", "lm");
    case {"co", "oo", "ho"}
        pattern = fullfile(src, "sub-" + mlsiemens.SiteConfig.id("e7x_subject"), "ses-*", "lm-" + key + "2");
    case "fdg"
        pattern = fullfile(src, "sub-" + mlsiemens.SiteConfig.id("e7x_subject"), "ses-*", "lm-fdg");
    otherwise
        error("mlsiemens:ValueError", "%s: unknown dataset %s", stackstr(), key)
end
[ses_glob, lm] = fileparts(pattern);
d = dir(ses_glob);  % sessions; dir() of the lm folder itself would list its contents
p = strings(1, 0);
for di = 1:numel(d)
    candidate = fullfile(d(di).folder, d(di).name, lm);
    if d(di).isdir && isfolder(candidate)
        p(end+1) = string(candidate); %#ok<AGROW>
    end
end
if ~isscalar(p)
    error("mlsiemens:FileNotFoundError", "%s: %i folders match %s", stackstr(), numel(p), pattern)
end
end
