classdef E7Recon
    %% Orchestrates e7 reconstructions of one listmode folder, as specified by
    %  mlsiemens.E7ReconSpec.  It plans the e7 runs, launches them in parallel, checks that each
    %  left images, assembles NIfTI products, and reports the outcome of every run in a table.
    %
    %  The listmode folder must lie in the project layout
    %      <home>/<project folder>/sourcedata/sub-*/ses-*/lm*
    %  from which home (SINGULARITY_HOME) and the project folder (PROJECT_FOLDER) are parsed and
    %  set where needed; callers need not setenv().
    %
    %  Examples:
    %      import mlsiemens.E7Recon mlsiemens.E7ReconSpec
    %      r = E7Recon(fullfile("D:", "CCIR_01211", "sourcedata", "sub-X", "ses-Y", "lm"));
    %
    %      % sliding windows, 10 s sliding by 1 s over the first 300 s
    %      T = r.run(E7ReconSpec.sliding_window("fdg", window=10, stride=1, duration=300));
    %
    %      % contiguous frames
    %      T = r.run(E7ReconSpec.contiguous("co", [3*ones(1,20) 5*ones(1,48)]));
    %
    %      % OSEM iterations with and without PSF, on one static frame; preview, then run
    %      specs = E7ReconSpec.static("fdg", 300).sweep(iterations=[2 4 8 12], psf=[true false]);
    %      disp(r.plan(specs))
    %      T = r.run(specs);
    %
    %      r.clean();  % afterwards, remove the listmode copies made for the runs
    %
    %  Design:  E7ReconSpec knows what to reconstruct (SRP); this class knows how to run it.
    %  The launcher is injected (DIP), by default cscript BMC.js, so that orchestration is
    %  testable without e7.  Folder and file conventions, and NIfTI assembly, are those of
    %  mlsiemens.BrainMoCo2, so products with default algorithm keep their established names.
    %
    %  Created 03-Dec-2026 by jjlee in repository mlsiemens/src/+mlsiemens.

    properties (SetAccess = immutable)
        lm_path (1,1) string     % source listmode folder; never modified
        n_workers (1,1) double   % e7 runs in parallel; 0 runs serially in this MATLAB
        dry_run (1,1) logical    % run() only plans
        check_env (1,1) logical  % assert the e7 installation before each run
        make_nifti (1,1) logical % assemble NIfTI from e7 images, and gather products in pet/
        launcher                 % [status, result] = launcher(lm_folder, params_file)
    end

    properties (Dependent)
        home            % e.g., "D:"
        lm_prefix       % e.g., "lm"
        pet_path        % ses_path/pet, where products are gathered
        project_folder  % e.g., "CCIR_01211"
        ses             % e.g., "ses-yyyymmddHHMMSS"
        ses_path
        sub             % e.g., "sub-X"
    end

    methods %% GET
        function g = get.home(this)
            g = this.parts_.home;
        end
        function g = get.lm_prefix(this)
            g = this.parts_.lm_prefix;
        end
        function g = get.pet_path(this)
            g = fullfile(this.ses_path, "pet");
        end
        function g = get.project_folder(this)
            g = this.parts_.project_folder;
        end
        function g = get.ses(this)
            g = this.parts_.ses;
        end
        function g = get.ses_path(this)
            g = string(fileparts(this.lm_path));
        end
        function g = get.sub(this)
            g = this.parts_.sub;
        end
    end

    methods
        function this = E7Recon(lm_path, opts)
            %% Args:
            %      lm_path {mustBeFolder}:  <home>/<project>/sourcedata/sub-*/ses-*/lm*, holding
            %          the listmode, its normalization and CT.
            %      opts.n_workers double = 5:  parallel e7 runs; each needs ~ a listmode of disk.
            %      opts.dry_run logical = false:  run() returns the plan, changing nothing.
            %      opts.check_env logical = true:  assert e7, JSRecon12 and BMC before each run.
            %      opts.make_nifti logical = true:  build NIfTI and gather products in pet/.
            %      opts.launcher function_handle = @mlsiemens.BrainMoCo2.cscript_bmc

            arguments
                lm_path {mustBeFolder}
                opts.n_workers (1,1) double {mustBeInteger, mustBeNonnegative} = 5
                opts.dry_run (1,1) logical = false
                opts.check_env (1,1) logical = true
                opts.make_nifti (1,1) logical = true
                opts.launcher function_handle = @mlsiemens.BrainMoCo2.cscript_bmc
            end
            lm_path = strip(string(lm_path), "right", filesep);
            this.lm_path = lm_path;
            this.parts_ = mlsiemens.E7Recon.parse_lm_path(lm_path);
            this.n_workers = opts.n_workers;
            this.dry_run = opts.dry_run;
            this.check_env = opts.check_env;
            this.make_nifti = opts.make_nifti;
            this.launcher = opts.launcher;
        end

        function report = clean(this, opts)
            %% removes the listmode copies made for e7 runs under ses_path/lm-*, keeping the
            %  source lm_path, e7 images and all logs; see BrainMoCo2.build_clean().
            %  opts.deep also removes sinograms and e7 images, which make_nifti needs.
            %  opts.dry_run reports only.  Returns a table of fqfn and bytes.

            arguments
                this mlsiemens.E7Recon
                opts.deep (1,1) logical = false
                opts.dry_run (1,1) logical = this.dry_run
            end
            restore = this.setenv_project(); %#ok<NASGU>
            bmc = mlsiemens.BrainMoCo2(source_lm_path=this.lm_path);
            report = bmc.build_clean(deep=opts.deep, dry_run=opts.dry_run);
        end

        function products = nifti(this, specs)
            %% assembles NIfTI from the e7 images of specs' completed runs, and gathers
            %  *.nii.gz, *.json and *.log of ses_path in pet_path.  Reruns need no e7.
            %  contiguous:  *createNiftiSimple-<tag>.nii.gz, frames in order
            %  sliding:     *createNiftiMovingAvgFrames<variant_tag>.nii.gz, frames interleaved
            %               over starts; see its json for timesMid
            %  both:        *createNiftiStatic-<tag>.nii.gz, BMC's static image of the first start
            %  Returns:
            %      products (1,:) string:  file prefixes of products made, before gathering.

            arguments
                this mlsiemens.E7Recon
                specs (1,:) mlsiemens.E7ReconSpec
            end
            restore = this.setenv_project(); %#ok<NASGU>
            import mlsiemens.BrainMoCo2

            products = strings(1, 0);
            for spec = specs
                rp = spec.bmc_params(spec.starts(1), this.ses_path);  % for the matrix of e7 images
                common = { ...
                    "tag", spec.tag, "tracer", spec.tracer, "lm_prefix", this.lm_prefix, ...
                    "time_delay", spec.starts(1), "recon_params", rp};
                try
                    ic = BrainMoCo2.createNiftiStatic( ...
                        this.sub, this.ses, common{:}, starts=spec.starts(1));
                    products(end+1) = ic.fileprefix; %#ok<AGROW>
                catch ME
                    handwarning(ME)
                end
                try
                    if spec.mode == "sliding"
                        ic = BrainMoCo2.createNiftiMovingAvgFrames( ...
                            this.sub, this.ses, common{:}, ...
                            tag0=spec.tag + spec.starts(1), ...
                            taus=spec.taus, ...
                            starts=spec.starts, ...
                            coarsening_time=Inf);
                        products(end+1) = this.rename_for_variant(ic.fileprefix, spec); %#ok<AGROW>
                    else
                        ic = BrainMoCo2.createNiftiSimple( ...
                            this.sub, this.ses, common{:}, taus=spec.taus, starts=spec.starts);
                        products(end+1) = ic.fileprefix; %#ok<AGROW>
                    end
                catch ME
                    handwarning(ME)
                end
            end

            ensuredir(this.pet_path);
            BrainMoCo2.deliver_products(this.sub, this.ses, source_pet_path=this.pet_path);
        end

        function T = plan(this, specs)
            %% the e7 runs that run(specs) would launch, one row per spec and start:
            %  tag, start (s), lm_folder (working copy of the listmode folder, under ses_path),
            %  LMFrames, n_frames, status "planned", elapsed_s NaN, message "".
            %  Throws mlsiemens:ValueError if two runs would share a working folder.

            arguments
                this mlsiemens.E7Recon
                specs (1,:) mlsiemens.E7ReconSpec
            end
            tag = strings(0, 1);
            start = zeros(0, 1);
            lm_folder = strings(0, 1);
            LMFrames = strings(0, 1);
            n_frames = zeros(0, 1);
            spec_index = zeros(0, 1);
            for si = 1:numel(specs)
                spec = specs(si);
                spec.validate();
                for st = spec.starts
                    tag(end+1, 1) = spec.tag; %#ok<AGROW>
                    start(end+1, 1) = st; %#ok<AGROW>
                    lm_folder(end+1, 1) = spec.lm_folder(this.lm_prefix, st); %#ok<AGROW>
                    LMFrames(end+1, 1) = spec.lmframes(st); %#ok<AGROW>
                    n_frames(end+1, 1) = numel(spec.taus); %#ok<AGROW>
                    spec_index(end+1, 1) = si; %#ok<AGROW>
                end
            end
            if numel(unique(lm_folder)) < numel(lm_folder)
                error("mlsiemens:ValueError", ...
                    "%s: runs share working folders, and would overwrite each other; " + ...
                    "give specs distinct algorithm, base_tag or label", stackstr())
            end
            status = repmat("planned", size(tag));
            elapsed_s = NaN(size(tag));
            message = strings(size(tag));
            T = table(tag, start, lm_folder, LMFrames, n_frames, status, elapsed_s, message, spec_index);
        end

        function T = run(this, specs)
            %% launches e7 for every row of plan(specs), n_workers at a time, then nifti(specs).
            %  One run's failure does not stop the others.  Returns the plan with, per run,
            %  status:  "ok"         e7 images found in ses_path/<lm_folder>-DynamicBMC
            %           "no_output"  the launcher returned, but left no image; see message
            %           "failed"     an error was thrown; see message
            %           "planned"    dry_run
            %  elapsed_s and message (the error, or the launcher's last output).

            arguments
                this mlsiemens.E7Recon
                specs (1,:) mlsiemens.E7ReconSpec
            end
            T = this.plan(specs);
            if this.dry_run
                return
            end

            J = height(T);
            status = T.status;
            elapsed_s = T.elapsed_s;
            message = T.message;
            job_specs = specs(T.spec_index);
            starts = T.start;
            lm_path = this.lm_path;
            project_folder = this.project_folder;
            launcher = this.launcher;
            check_env = this.check_env;

            if this.n_workers > 0 && isempty(gcp("nocreate"))
                parpool("Processes", this.n_workers);  % explicit; the default profile may be a cluster
            end
            parfor (j = 1:J, this.n_workers)
                [status(j), elapsed_s(j), message(j)] = mlsiemens.E7Recon.run_one( ...
                    lm_path, project_folder, job_specs(j), starts(j), launcher, check_env);
            end
            T.status = status;
            T.elapsed_s = elapsed_s;
            T.message = message;

            if this.make_nifti
                done = unique(T.spec_index(T.status == "ok"));
                this.nifti(specs(done));
            end
        end
    end

    methods (Static)
        function parts = parse_lm_path(lm_path)
            %% Returns struct with home, project_folder, sub, ses, lm_prefix of
            %  <home>/<project_folder>/sourcedata/<sub>/<ses>/<lm_prefix>

            arguments
                lm_path (1,1) string
            end
            ss = split(lm_path, filesep)';
            k = find(ss == "sourcedata", 1, "last");
            ok = ~isempty(k) && k >= 2 && numel(ss) == k + 3 && ...
                startsWith(ss(end-2), "sub-") && startsWith(ss(end-1), "ses-") && startsWith(ss(end), "lm");
            if ~ok
                error("mlsiemens:ValueError", ...
                    "%s: expected <home>%s<project>%ssourcedata%ssub-*%sses-*%slm*; received %s", ...
                    stackstr(), filesep, filesep, filesep, filesep, filesep, lm_path)
            end
            parts.home = join(ss(1:k-2), filesep);
            if isempty(parts.home) || ismissing(parts.home)
                parts.home = "";
            end
            parts.project_folder = ss(k-1);
            parts.sub = ss(k+1);
            parts.ses = ss(k+2);
            parts.lm_prefix = ss(k+3);
        end

        function [status, elapsed_s, message] = run_one(lm_path, project_folder, spec, start, launcher, check_env)
            %% one e7 run, safe to call on a parallel worker:  copies lm_path to its working
            %  folder, writes the parameter file beside it, launches, and moves this run's
            %  results from sub-*/+Output to the session.  Never throws.

            t0 = tic;
            status = "failed";
            message = "";
            pwd0 = pwd;
            try
                setenv("PROJECT_FOLDER", project_folder);  % workers don't inherit the client's
                ses_path = string(fileparts(lm_path));
                [~, lm_prefix] = fileparts(lm_path);
                lm_folder = spec.lm_folder(lm_prefix, start);
                work_path = fullfile(ses_path, lm_folder);

                % working copy of listmode; restored if build_clean() emptied an earlier one
                if ~isfolder(work_path) || isempty(dir(fullfile(work_path, "*.ptd")))
                    copyfile(lm_path, work_path);
                end
                bmc = mlsiemens.BrainMoCo2(source_lm_path=work_path);
                if check_env
                    bmc.check_env();
                end

                % as BrainMoCo2.source_pet_path, e.g., pet-start3, but only renaming the folder
                params_path = fullfile(ses_path, regexprep(lm_folder, "^lm", "pet"));
                ensuredir(params_path);
                params = spec.bmc_params(start, params_path);
                params.writelines();

                cd(params_path);
                [~, r] = launcher(work_path, params.fqfilename);
                cd(pwd0);
                bmc.move_own_output();

                if isempty(dir(fullfile(ses_path, lm_folder + "-DynamicBMC", "*.v")))
                    status = "no_output";
                    message = mlsiemens.E7Recon.tail(r);
                else
                    status = "ok";
                end
            catch ME
                cd(pwd0);
                message = string(ME.identifier) + ": " + string(ME.message);
            end
            elapsed_s = toc(t0);
        end
    end

    %% PRIVATE

    properties (Access = private)
        parts_
    end

    methods (Access = private)
        function prefix = rename_for_variant(this, prefix, spec)
            %% BrainMoCo2.createNiftiMovingAvgFrames() names its product without the tag;
            %  append variant_tag so that variants don't overwrite each other.

            if spec.variant_tag == ""
                return
            end
            prefix1 = prefix + spec.variant_tag;
            for x = [".nii.gz", ".json", ".log"]
                f = fullfile(this.ses_path, prefix + x);
                if isfile(f)
                    movefile(f, fullfile(this.ses_path, prefix1 + x));
                end
            end
            prefix = prefix1;
        end

        function restore = setenv_project(this)
            %% sets SINGULARITY_HOME and PROJECT_FOLDER, by which BrainMoCo2 locates the
            %  session; they are reset when the returned onCleanup is cleared.

            home0 = getenv("SINGULARITY_HOME");
            proj0 = getenv("PROJECT_FOLDER");
            restore = onCleanup(@() cellfun(@setenv, ...
                {'SINGULARITY_HOME', 'PROJECT_FOLDER'}, {home0, proj0}));
            setenv("SINGULARITY_HOME", this.home);
            setenv("PROJECT_FOLDER", this.project_folder);
        end
    end

    methods (Static, Access = private)
        function t = tail(r, n)
            %% last n lines of a launcher's output, for the report
            if nargin < 2; n = 5; end
            lines = splitlines(strip(string(r)));
            lines = lines(strlength(lines) > 0);
            t = "";
            if ~isempty(lines)
                t = join(lines(max(1, end-n+1):end), " | ");
            end
        end
    end
end
