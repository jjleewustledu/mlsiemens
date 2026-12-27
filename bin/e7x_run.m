function T = e7x_run(dataset, specs, opts)
%% E7X_RUN runs E7ReconSpec(s) on one dataset of the e7 exploration campaign (SPEC-E7X), and
%  appends the report table of E7Recon.run() to the campaign's run log (requirement V-1).
%
%  Args:
%      dataset (1,1) string:  key of e7x_datasets(), e.g., "o15air", "fdgwater", "co", "oo", "ho", "fdg"
%      specs (1,:) mlsiemens.E7ReconSpec
%      opts.n_workers double = 5
%      opts.dry_run logical = false
%      opts.label string = "":  free text recorded with every row, e.g., "phase0-smoke"
%      opts.clean_batches logical = false:  run the specs in batches of about n_workers e7 runs,
%          removing the working copies of listmode after each batch (requirement D-5); for
%          large listmode
%  Returns:
%      T table:  as E7Recon.run(), with columns dataset, label, commit and when prepended.
%
%  Human sessions are named by tracer; session folders are resolved from E7X_HOME at run time
%  and are not recorded in the log (requirement D-3).

arguments
    dataset (1,1) string
    specs (1,:) mlsiemens.E7ReconSpec
    opts.n_workers (1,1) double = 5
    opts.dry_run (1,1) logical = false
    opts.label (1,1) string = ""
    opts.clean_batches (1,1) logical = false
end

lm_path = e7x_datasets(dataset);
r = mlsiemens.E7Recon(lm_path, n_workers=opts.n_workers, dry_run=opts.dry_run);
if opts.clean_batches && ~opts.dry_run
    T = table();
    n_runs = cumsum(arrayfun(@(s) numel(s.starts), specs));
    batch = ceil(n_runs / max(opts.n_workers, 1));
    for b = unique(batch)
        T = [T; r.run(specs(batch == b))]; %#ok<AGROW>
        r.clean();
    end
else
    T = r.run(specs);
end

n = height(T);
[~, commit] = system(sprintf('git -C "%s" rev-parse --short HEAD', fileparts(fileparts(mfilename("fullpath")))));
T = addvars(T, repmat(dataset, n, 1), repmat(opts.label, n, 1), repmat(string(strtrim(commit)), n, 1), ...
    repmat(string(datetime("now", Format="yyyy-MM-dd'T'HH:mm:ss")), n, 1), ...
    Before=1, NewVariableNames=["dataset", "label", "commit", "when"]);
T.lm_folder = [];  % working-folder names add nothing to tag and start

if ~opts.dry_run
    log_path = e7x_datasets("log");
    ensuredir(log_path);
    fqfn = fullfile(log_path, "e7x_runs_" + dataset + ".csv");  % one per dataset: runs on datasets overlap
    writetable(T, fqfn, WriteMode="append", WriteVariableNames=~isfile(fqfn));
end
end
