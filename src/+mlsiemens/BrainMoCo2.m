classdef BrainMoCo2 < handle & mlsystem.IHandle
    %% builds PET imaging with JSRecon12 & e7 & Inki Hong's BrainMotionCorrection
    %  
    %  Created 03-Jan-2023 01:19:28 by jjlee in repository /Users/jjlee/MATLAB-Drive/mlsiemens/src/+mlsiemens.
    %  Developed on Matlab 9.13.0.2105380 (R2022b) Update 2 for MACI64.  Copyright 2023 John J. Lee.
    
    properties (Constant)
        N_PROC = 10
        USE_SKIP = true
    end

    properties
        bin_version_folder = "bin.win64-VG80"
        recon_params  % := mlsiemens.JSReconParams() | mlsiemens.BrainMoCoParams2()
    end

    properties (Dependent)
        inki_home
        jsrecon_home
        jsrecon_js
        lm_prefix
        output_path
        project_drive
        project_path
        service_home
        siemens_home
        source_lm_path
        source_pet_path
        source_ses_path
        source_sub_path
        source_sub_table_fqfn
        test_lm_Path
        test_project_path
    end

    methods %% GET
        function g = get.inki_home(this)
            g = fullfile("C:", "Inki");
        end
        function g = get.jsrecon_home(this)
            g = fullfile("C:", "JSRecon12");
        end
        function g = get.jsrecon_js(this)
            g = fullfile(this.jsrecon_home, "JSRecon12.js");
        end
        function g = get.lm_prefix(this)
            g = mybasename(this.source_lm_path);
        end
        function g = get.output_path(this)
            g = fullfile( ...
                myfileparts(myfileparts(this.source_lm_path)), "+Output");
        end
        function g = get.project_drive(this)
            ss = strsplit(this.source_lm_path, filesep);
            g = ss(1);
        end
        function g = get.project_path(this)
            ss = strsplit(this.source_lm_path, filesep);
            g = fullfile(ss(1), ss(2));
        end
        function g = get.service_home(this)
            g = fullfile("C:", "Service");
        end
        function g = get.siemens_home(this)
            g = fullfile("C:", "Siemens");
        end
        function g = get.source_lm_path(this)
            g = this.source_lm_path_;
        end
        function g = get.source_pet_path(this)
            g = strrep(this.source_lm_path, "lm", "pet");
            ensuredir(g);
        end
        function g = get.source_ses_path(this)
            g = myfileparts(this.source_lm_path);
        end
        function g = get.source_sub_path(this)
            g = myfileparts(this.source_ses_path);
        end
        function g = get.source_sub_table_fqfn(this)
            g = fullfile(this.source_sub_path, "source_sub_table.mat");
        end
        function g = get.test_lm_Path(this)
            g = fullfile(this.project_drive, "MyBMCProject", "+Input", "VisionTestData");
        end
        function g = get.test_project_path(this)
            ss = strsplit(this.test_lm_path, filesep);
            g = fullfile(ss(1), ss(2));
        end
    end

    methods
        function this = BrainMoCo2(opts)
            %  Args:
            %  opts.source_lm_path {mustBeFolder} = pwd; used to parse folder hierarchies

            arguments
                opts.source_lm_path {mustBeFolder} = pwd
            end
            assert(contains(opts.source_lm_path, "lm"), stackstr())
            this.source_lm_path_ = convertCharsToStrings(opts.source_lm_path);

            assert(~isemptytext(getenv("PROJECT_FOLDER")))
        end
        
        function report = build_clean(this, opts)
            %% removes duplicate copies of listmode made for, or by, reconstructions:  *.ptd and
            %  *.l under the session's lm-* folders, e.g., copies by create_tagged() and
            %  build_sub_table(), and listmode converted by JSRecon12/BMC.js.  The session's own
            %  lm/ is never touched, and no folder is removed, so text files and logs of recons
            %  (*.txt, *.log, *.bat, *.hdr, *.mhdr, ...) are kept for provenance.
            %
            %  opts.deep additionally removes large binary intermediates (*.s, *.i, nac*.v, and
            %  *.v already delivered as NIfTI), again keeping their headers.
            %  opts.dry_run reports without deleting.
            %  opts.tag, opts.tag0, opts.starts are unused; kept for callers.
            %
            %  Returns report, a table of fqfn and bytes for each file deleted (or, if dry_run,
            %  to be deleted); an empty table means none was found.

            arguments
                this mlsiemens.BrainMoCo2
                opts.tag string {mustBeTextScalar} = "-start"
                opts.tag0 string {mustBeTextScalar} = "-start0"
                opts.starts double = 0
                opts.deep logical = false % deep clean to minimize storage
                opts.dry_run logical = false
            end

            patterns = ["*.ptd", "*.l"];
            if opts.deep
                patterns = [patterns, "*.s", "*.i", "nac*.v", "*-ac_mc_*_*.v", "*-dynamic_mc*_*_*.v"];
            end

            folders = dir(fullfile(this.source_ses_path, "lm-*"));
            folders = folders([folders.isdir]);
            fqfns = strings(0, 1);
            for f = asrow(folders)
                for p = patterns
                    found = dir(fullfile(f.folder, f.name, "**", p));
                    found = found(~[found.isdir]);
                    for fd = asrow(found)
                        fqfns = [fqfns; string(fullfile(fd.folder, fd.name))]; %#ok<AGROW>
                    end
                end
            end
            fqfns = unique(fqfns);
            bytes = zeros(size(fqfns));
            for fi = 1:numel(fqfns)
                d = dir(fqfns(fi));
                bytes(fi) = d.bytes;
            end
            report = table(fqfns, bytes, VariableNames=["fqfn", "bytes"]);

            verb = "deleting";
            if opts.dry_run
                verb = "would delete";
            end
            fprintf("%s: %s %i duplicate listmode or intermediate files, %.3g GB, under %s\n", ...
                stackstr(), verb, numel(fqfns), sum(bytes)/2^30, fullfile(this.source_ses_path, "lm-*"));
            if opts.dry_run
                return
            end
            for fi = 1:numel(fqfns)
                try
                    fileattrib(fqfns(fi), '+w');
                    delete(fqfns(fi));
                catch ME
                    handwarning(ME)
                end
            end
        end
        
        function build_IF2Dicom(this, opts)
            arguments
                this mlsiemens.BrainMoCo2
                opts.source {mustBeFolder}
                opts.dest {mustBeFolder}
                opts.tag0 string {mustBeTextScalar} = ""
            end

            pwd0 = pushd(opts.source);
            vhdr = this.lm_prefix+opts.tag0+"-BMC-LM-00-dynamic_mc0_000_000.v.hdr";
            if2dicom_js = fullfile("C:", "JSRecon12", "IF2Dicom.js");
            mlsiemens.JSRecon12.cscript(if2dicom_js, [vhdr, "Run-05-lm"+opts.tag0+"-BMC-LM-00-IF2Dicom.txt"]);

            try
                mlsiemens.BrainMoCoBuilder.dcm2niix( ...
                    fullfile(opts.source, mybasename(vhdr)+".v-DICOM"), ...
                    o=opts.dest, ...
                    toglob_mhdr="*-dynamic_mc0.mhdr", ...
                    toglob_vhdr="*-dynamic_mc0_000_000.v.hdr");
                if2mip_js = fullfile("C:", "JSRecon12", "IF2MIP", "IF2MIP.js");
                mlsiemens.JSRecon12.cscript(if2mip_js, vhdr);
            catch ME
                handwarning(ME)
            end

            try
                movefile(fullfile(opts.source, "*.png"), opts.dest)
            catch ME
                handwarning(ME)
            end
            popd(pwd0);
        end
        
        function build_jsr(this, opts)
            arguments
                this mlsiemens.BrainMoCo2
                opts.Skip {mustBeInteger} = 0
                opts.LMFrames {mustBeTextScalar} = "0:120"
                opts.model {mustBeTextScalar} = "Vision"
                opts.tracer {mustBeTextScalar} = "oo"
                opts.filepath {mustBeFolder} = this.source_pet_path % for BMC params file (.txt)
                opts.tag string {mustBeTextScalar} = ""
                opts.starts double {mustBeScalarOrEmpty} = 0
                opts.is_dyn logical = false
            end
            tagged = opts.tag+opts.starts;
            if ~isemptytext(tagged) && ~startsWith(tagged, "-")
                tagged = "-"+tagged;
            end

            this.check_env();

            % cscript JSRecon12.js
            pwd0 = pushd(this.source_pet_path);
            copts = namedargs2cell(opts);
            jsrp = mlsiemens.JSReconParams(copts{:});
            jsrp.writelines();
            this.recon_params = jsrp;
            [~,r] = mlsiemens.JSRecon12.cscript_jsrecon12(this.source_lm_path, jsrp.fqfilename);
            disp(r)
            popd(pwd0);

            % run Run-99-lm-start*-LM-00-All.bat
            bat_path = fullfile( ...
                this.source_ses_path, this.lm_prefix+tagged+"-Converted", this.lm_prefix+tagged+"-LM=00");
            pwd1 = pushd(bat_path);
            [~,r] = mysystem("Run-99-"+this.lm_prefix+tagged+"-LM-00-All.bat");
            disp(r)

            % try
            %     rmdir(fullfile(this.source_ses_path, this.lm_prefix+tagged), "s");
            %     rmdir(fullfile(this.source_ses_path, this.lm_prefix+tagged+"-BMC"), "s");
            % catch ME
            %     handwarning(ME)
            % end
            % try
            %     delete(fullfile(this.source_ses_path, this.lm_prefix+tagged+"-BMC-Converted", this.lm_prefix+tagged+"-BMC-LM-00", "*.l"));
            %     delete(fullfile(this.source_ses_path, this.lm_prefix+tagged+"-BMC-Converted", this.lm_prefix+tagged+"-BMC-LM-00", "*.v"));
            % catch ME
            %     handwarning(ME)
            % end
            popd(pwd1);
        end
        
        function build_scan(this, opts)
            arguments
                this mlsiemens.BrainMoCo2
                opts.Skip {mustBeInteger} = 0
                opts.LMFrames {mustBeTextScalar} = "0:10,10,10,10,10,10,10,10,10,10,10,10"
                opts.model {mustBeTextScalar} = "Vision"
                opts.tracer {mustBeTextScalar} = "fdg"
                opts.filepath {mustBeFolder} = this.source_pet_path % for BMC params file (.txt)
                opts.tag string {mustBeTextScalar} = "-start"
                opts.tag0 string {mustBeTextScalar} = "-start0"
                opts.starts double {mustBeScalarOrEmpty} = 0
                opts.is_dyn logical = true
                opts.doIF2Dicom logical = false
                opts.do_jsr logical = false
                opts.do_bmc logical = true
                opts.res {mustBeInteger} = 440
                opts.fbp {mustBeInteger} = 0
                opts.psf {mustBeInteger} = 1
                opts.tof {mustBeInteger} = 1
                opts.iter {mustBeInteger} = 4
                opts.nac_flag {mustBeInteger} = 0
                opts.abs_flag {mustBeInteger} = 1
                opts.clean_up logical = true
            end
            copts = namedargs2cell(opts);
            this.check_env();

            pwd0 = pushd(this.source_pet_path);

            if opts.do_jsr
                % cscript JSRecon.js
                if startsWith(opts.tracer, "oo")
                    pwd0 = pushd(this.source_pet_path);
                    jsrp = mlsiemens.JSReconParams(copts{:});
                    jsrp.writelines();
                    this.recon_params = jsrp;
                    [~,r] = mlsiemens.JSRecon12.cscript_jsrecon12(this.source_lm_path, jsrp.fqfilename);
                    disp(r)
                    path00 = fullfile(this.source_pet_path+"-Converted", this.lm_prefix+opts.tag0+"-LM-00");
                    [~,r] = mysystem(fullfile(path00, sprintf("Run-99-"+this.lm_prefix+opts.tag0+"-LM-00-All.bat")));
                    disp(r)
                    popd(pwd0);
                end
            end

            if opts.do_bmc
                % cscript BMC.js
                bmcp = mlsiemens.BrainMoCoParams2(copts{:});
                bmcp.writelines();
                this.recon_params = bmcp;
                [~,r] = this.cscript_bmc(this.source_lm_path, bmcp.fqfilename);
                disp(r)
                this.move_own_output();
            end

            % IF2Dicom & IF2MIP
            if opts.doIF2Dicom
                this.build_IF2Dicom( ...
                    source=fullfile(this.source_lm_path+"-BMC-Converted", this.lm_prefix+opts.tag0+"-BMC-LM-00"), ...
                    dest=this.source_ses_path, ...
                    tag0=opts.tag0);
            end
            
            popd(pwd0);
        end

        function build_single(this, opts)
            % See also: createNiftiMovingAvgRepair()
            % LMFrames=lmframes, tracer=opts.tracer, tag=tag+starts(ti)+"-repair"

            arguments
                this mlsiemens.BrainMoCo2
                opts.Skip {mustBeInteger} = 0
                opts.LMFrames {mustBeTextScalar} = "0:10"
                opts.model {mustBeTextScalar} = "Vision"
                opts.tracer {mustBeTextScalar} = "oo"
                opts.filepath {mustBeFolder} = this.source_pet_path % for BMC params file (.txt)
                opts.tag string {mustBeTextScalar} = "-single-start"
                opts.tag0 string {mustBeTextScalar} = "-single-start0"
                opts.starts double {mustBeScalarOrEmpty} = 0
                opts.is_dyn logical = true
                opts.doIF2Dicom logical = false
                opts.clean_up logical = true
            end
            tagged = opts.tag+opts.starts;
            if ~isemptytext(tagged) && ~startsWith(tagged, "-")
                tagged = "-"+tagged; %#ok<NASGU>
            end
            this.check_env();

            % cscript BMC.js
            pwd0 = pushd(this.source_pet_path);
            copts = namedargs2cell(opts);
            bmcp = mlsiemens.BrainMoCoParams2(copts{:});
            bmcp.doConventional = true; % <-
            bmcp.doBMCRecon = false;    % <-
            bmcp.doBMCDynamic = false;  % <-
            bmcp.writelines();
            this.recon_params = bmcp;
            [~,r] = this.cscript_bmc(this.source_lm_path, bmcp.fqfilename);
            disp(r)

            this.move_own_output();

            % IF2Dicom & IF2MIP
            if opts.doIF2Dicom 
                this.build_IF2Dicom( ...
                    source=fullfile(this.source_lm_path+"-BMC-Converted", this.lm_prefix+opts.tag0+"-BMC-LM-00"), ...
                    dest=this.source_ses_path, ...
                    tag0=opts.tag0);
            end
            
            popd(pwd0);
        end

        function build_sub(this, opts)
            arguments
                this mlsiemens.BrainMoCo2
                opts.ses0 double = 1
                opts.ses1 double = [] % continue with subsequent rows of build_sub_table() if runtime err
                opts.sesF double = []
                opts.tag string {mustBeTextScalar} = "-start"
                opts.starts double {mustBeScalarOrEmpty} = 0
                opts.tracers {mustBeText} = ["co", "oc", "oo", "ho", "fdg"]
                opts.clean_up logical = false
                opts.do_jsr logical = false
                opts.do_bmc logical = true
                opts.nifti_only logical = false
                opts.reuse_source_sub_table logical = false
            end

            % store session info in source_sub_table.mat
            if ~opts.reuse_source_sub_table
                if isfile(this.source_sub_table_fqfn)
                    new_fqfn = myfileprefix(this.source_sub_table_fqfn) ...
                        + "_" + string(datetime("now", Format="yyyyMMddHHmmss")) + ".mat";
                    movefile(this.source_sub_table_fqfn, new_fqfn);
                end
                T = this.build_sub_table();
            else
                ld = load(this.source_sub_table_fqfn);
                T = ld.T;
            end

            if ~isempty(opts.ses1)
                opts.ses0 = opts.ses1;
            end
            if isempty(opts.sesF)
                opts.sesF = size(T, 1);
            end
            for sesi = opts.ses0:opts.sesF
                try
                    apath = this.adjust_lmpath(T{sesi, "lmpath"});
                    atracer = T{sesi, "trc"};
                    if ~contains(atracer, opts.tracers); continue; end
                    thetaus = T{sesi, "taus"}{1};
                    thestarts = T{sesi, "starts"}{1};
                    thetimedelays = T{sesi, "timedelays"}{1};

                    pwd0 = pushd(apath);
                    if isnumeric(thetaus)
                        tic
                        try
                            mlsiemens.BrainMoCo2.create_moving_average( ...
                                apath, tracer=atracer, taus=thetaus, starts=thestarts, time_delay=thetimedelays, ...
                                do_jsr=opts.do_jsr, do_bmc=opts.do_bmc, nifti_only=opts.nifti_only);
                        catch ME
                            disp(ME)
                        end
                        toc
                    end
                    if iscell(thetaus)
                        for parti = 1:length(thetaus)
                            tic
                            try
                                mlsiemens.BrainMoCo2.create_moving_average( ...
                                    apath, tracer=atracer, taus=thetaus{parti}, starts=thestarts{parti}, time_delay=thetimedelays(parti), ...
                                    do_jsr=opts.do_jsr, do_bmc=opts.do_bmc, nifti_only=opts.nifti_only);
                            catch ME
                                disp(ME)
                            end
                            toc
                        end
                    end
                    popd(pwd0);
                catch ME
                    handwarning(ME)
                end
            end
            
            % delete large files
            if opts.clean_up
                this.build_clean(tag=opts.tag, starts=opts.starts);
            end
        end
        
        function T = build_sub_table(this)
            import mlsiemens.BrainMoCoBuilder.siemens_get_tracer

            % ptds from mglob
            ptds = mglob(fullfile(this.source_sub_path, "**", "*LISTMODE*.ptd"));
            ptds = ptds(~contains(ptds, "lm-"));
            sess = mglob(fullfile(this.source_sub_path, "ses-*"));
            sess = sess(this.has_date_and_time(sess));
            assert(length(ptds) == length(sess))

            % all tracers
            for idx = 1:length(ptds)
                trcs(idx) = siemens_get_tracer(ptds(idx), do_lower=true); %#ok<AGROW>
            end

            % all taus
            taus = cell(size(trcs));
            for idx = 1:length(taus)
                switch convertStringsToChars(trcs(idx))
                    case 'co'
                        taus{idx} = 60*ones(1,5);
                        %taus{idx} = 10*ones(1,29);
                    case 'oo'
                        taus{idx} = {10*ones(1,3), 20*ones(1,4)};
                        %taus{idx} = {10,10,10, 20,20,20,20};
                    case 'ho'
                        taus{idx} = 10*ones(1,11);
                    case 'fdg'
                        taus{idx} = {10*ones(1,30), 300*ones(1,11)};
                    otherwise
                        error("mlsiemens:ValueError", stackstr())
                end            
            end
            assert(iscell(taus))

            % all starts
            starts = cell(size(trcs));
            for idx = 1:length(starts)
                switch convertStringsToChars(trcs(idx))
                    case 'co'
                        starts{idx} = 0;
                        %starts{idx} = 0:9;
                    case 'oo'
                        starts{idx} = {0:9, 0};
                        %starts{idx} = {0:9,0:9,0:9, 0,0,0,0};
                    case 'ho'
                        starts{idx} = 0:9;
                    case 'fdg'
                        starts{idx} = {0:9, 0};
                    otherwise
                        error("mlsiemens:ValueError", stackstr())
                end            
            end
            assert(iscell(starts))

            % all time_delays
            timedelays = cell(size(trcs));
            for idx = 1:length(timedelays)
                switch convertStringsToChars(trcs(idx))
                    case 'co'
                        timedelays{idx} = 0;
                    case 'oo'
                        timedelays{idx} = [0, 30];
                        %timedelays{idx} = [0,10,20, 30,50,70,90];
                    case 'ho'
                        timedelays{idx} = 0;
                    case 'fdg'
                        timedelays{idx} = [0, 300];
                    otherwise
                        error("mlsiemens:ValueError", stackstr())
                end            
            end
            assert(iscell(timedelays))

            % unique tracers, their num of copies
            utrcs = unique(trcs);
            n = containers.Map;
            for idx = 1:length(utrcs)
                n(utrcs(idx)) = sum(utrcs(idx) == trcs);
            end

            % lmfolders ~ "lm-trc1", "lm-trc2", ...
            lmfolders = "lm-" + trcs;
            for idx = 1:length(utrcs)
                num = n(utrcs(idx));
                if num > 1
                    selected = strcmp(trcs, utrcs(idx));
                    lmfolders(selected) = lmfolders(selected) + (1:num);
                end
            end

            % copy "lm" to lmfolders
            for idx = 1:length(ptds)
                lm_pth = myfileparts(ptds(idx));
                ses_pth = myfileparts(lm_pth);
                lmpaths(idx) = fullfile(ses_pth, lmfolders(idx)); %#ok<AGROW>
                if isfolder(lm_pth) && ~isfolder(lmpaths(idx))
                    copyfile(lm_pth, lmpaths(idx));
                end
            end
            
            % reform ptd listing
            for idx = 1:length(ptds)
                ptds1(idx) = fullfile(lmpaths(idx), mybasename(ptds(idx))+".ptd"); %#ok<AGROW>
                assert(isfile(ptds1(idx)))
            end

            % tabulate            
            T = table(ascol(ptds1), ascol(trcs), ascol(taus), ascol(starts), ascol(timedelays), ascol(lmpaths), ...
                VariableNames={'ptd', 'trc', 'taus', 'starts', 'timedelays', 'lmpath'});
            save(this.source_sub_table_fqfn, "T");
        end
        
        function moved = move_own_output(this)
            %% moves this recon's results, output_path/<lm_prefix>-*, e.g. +Output/lm-start8-DynamicBMC,
            %  to source_ses_path.  Parallel recons (create_v_moving_average's parfor) share one
            %  output_path, so moving all of +Output/* moved other workers' unfinished results
            %  (MATLAB:MOVEFILE:OSError; BMC.js "Permission denied") and split their folders.
            %  The "-" after lm_prefix keeps lm-start1 from matching lm-start10-*.
            %  Returns the folders moved.

            g = mglob(fullfile(this.output_path, this.lm_prefix + "-*"));
            g = g(isfolder(g));
            moved = strings(1, 0);
            for gi = 1:numel(g)
                try
                    movefile(g(gi), this.source_ses_path);
                    moved = [moved, g(gi)]; %#ok<AGROW>
                catch ME
                    handwarning(ME)
                end
            end
        end

        function check_env(this)
            % e7 requirements
            assert(strcmpi('PCWIN64', computer), ...
                'mlsiemens.{JSRecon12,BrainMoCo2} require e7 in Microsoft Windows 64-bit')
            assert(isfolder(fullfile('C:', 'JSRecon12')))
            assert(isfolder(fullfile('C:', 'Service')))
            assert(isfolder(fullfile('C:', 'Siemens', 'PET', this.bin_version_folder)))

            % See also "BMC-Install&Test+DYN.docx"
            % BMC requirements, section B.1
            assert(isfile(this.jsrecon_js))
            assert(isfile(fullfile(this.inki_home, 'coregister.exe')))
            assert(isfile(fullfile(getenv("JJL_HOME"), "MyBMCProject", "MyVisionParams.txt")))

            % Siemens BMC.js copies all dynamic frames once per frame unless patched; see bmc_js_state()
            bmc_js = fullfile(this.jsrecon_home, "BrainMotionCorrection", "BMC.js");
            state = mlsiemens.BrainMoCo2.bmc_js_state(bmc_js);
            if state ~= "patched"
                warning("mlsiemens:RuntimeWarning", ...
                    "%s: %s is %s; its Dynamic BMC collection copies every frame once per frame " + ...
                    "(~97 GB per 29-frame start for sub-108293).  Add ""break;"" after the " + ...
                    "dynamic_mc wildcard CopyFile, as on MATTA 2026-10-31.", stackstr(), bmc_js, state)
            end
        end
    end

    methods (Static)
        function ic = addJsonMetadata(ic, v_fqfn)
            %% ADDJSONMETADATA to object understood by mlfourd.ImagingContext2
            %  Args:
            %      ic {mustBeNonempty}
            %      v_fqfn {mustBeFile}

            arguments
                ic {mustBeNonempty}
                v_fqfn {mustBeFile}
            end
            ic = mlfourd.ImagingContext2(ic);

            % assign vhdr
            try
                vhdr_fqfn = v_fqfn+".hdr";
                vhdr = readline(vhdr_fqfn);
            catch ME
                handwarning(ME)
                vhdr = "";
            end

            % assign mhdr
            re = regexp(v_fqfn, "(?<fqfp>\S+_mc(\d|))_\d{3}_\d{3}.v", "names");
            try
                mhdr_fqfn = re.fqfp+".mhdr";
                mhdr = readline(mhdr_fqfn);
            catch ME
                handwarning(ME)
                mhdr = "";
            end
            
            % assign struct
            st.(mybasename(re.fqfp)) = struct("mhdr", mhdr, "vhdr", vhdr);
            ic.addJsonMetadata(st);
        end
        
        function apath = adjust_lmpath(apath)
            if contains(computer, "PCWIN64")
                apath = strrep(apath, "/data/nil-bluearc/vlassenko/jjlee/Singularity", "d:"); % KLUDGE
                apath = strrep(apath, "/home/usr/jjlee/mnt/CHPC_scratch/Singularity", "d:");  % KLUDGE
                apath = strrep(apath, "/", filesep);
            end
            if contains(computer, "GLNXA64")
                if contains(hostname, "vglab2")
                    apath = strrep(apath, "D:", "/vgpool02/data2/jjlee/Singularity"); % KLUDGE
                else
                    apath = strrep(apath, "D:", "/data/nil-bluearc/vlassenko/jjlee/Singularity"); % KLUDGE
                end
                apath = strrep(apath, "\", filesep);
            end
        end

        function idx = coarsening_index(taus, opts)
            %% index at which coarsening should commence
            %  partition N -> N1 + N2; N1 = coarsening_time() - 1

            arguments
                taus {mustBeNumeric}
                opts.coarsening_time double = 3600 % sec
            end
            timesMid = cumsum(taus) - taus/2;
            [~,idx] = max(timesMid > opts.coarsening_time);
        end

        function ic = createNiftiCumul2frames(sub, ses, opts)
            arguments
                sub {mustBeTextScalar}
                ses {mustBeTextScalar}
                opts.taus double = [2*ones(1,30) 10*ones(1,24)] % ordered per NIfTI, for easy testing
                opts.time0 double = 0
                opts.tag string {mustBeTextScalar} = "-start"
                opts.tag0 string {mustBeTextScalar} = "-start0"
                opts.folder_tag {mustBeTextScalar} = "-DynamicBMC"
                opts.v_tag {mustBeTextScalar} = "-BMC-LM-00-dynamic_mc0"
                opts.tracer {mustBeTextScalar} = "unknown"
                opts.recon_params mlsiemens.IReconParams = mlsiemens.BrainMoCoParams2()
            end
            ses_path = fullfile(getenv("SINGULARITY_HOME"), getenv("PROJECT_FOLDER"), "sourcedata", sub, ses);
            starts = cumsum(opts.taus) - opts.taus + opts.time0;
            M = length(opts.taus);
            img = mlsiemens.BrainMoCo2.zeros(opts.recon_params, dim4=M);

            % time-averages of activity ~ [\bar{alpha}, \bar{beta}, \bar{gamma}, ...]
            for starti = 1:M
                tagged = opts.tag+starts(starti);
                cumpath = fullfile(getenv("SINGULARITY_HOME"), ...
                    getenv("PROJECT_FOLDER"), "sourcedata", sub, ses, this.lm_prefix+tagged+opts.folder_tag);             
                v_fqfn = fullfile(cumpath, this.lm_prefix+tagged+"-BMC-LM-00-dynamic_mc0_000_000.v");
                if ~isfile(v_fqfn)
                    continue
                end
                img(:,:,:,starti)  = mlsiemens.BrainMoCo2.vread(v_fqfn); % [\bar{alpha}, \bar{beta}, \bar{gamma}, ...]
            end

            % aufbau ifc with cumulative time-integrals of activity
            fileprefix = sub+"_"+ses+"_trc-"+opts.tracer+"_proc-"+stackstr(use_dashes=true);
            proto = mlsiemens.BrainMoCo2.ic_prototype( ...
                v_fqfn=mlsiemens.BrainMoCo2.find_v_prototype( ...
                    ses_path, lm_prefix="lm*", tag=opts.tag, folder_tag=opts.folder_tag), ...
                recon_params=opts.recon_params);
            ifc = proto.imagingFormat;
            ifc.img = img;
            ifc.filepath = ses_path;
            ifc.fileprefix = fileprefix+"-bar-alpha";

            ifc.save();

            % differentiate cumulative time-integrals of activity;
            ic = mlfourd.ImagingContext2(ifc);
            ic = mlsiemens.BrainMoCo2.cumul2frames(ic, taus=opts.taus);
            ic.fileprefix = fileprefix;
            ic.save();
        end
        
        function ic = createNiftiDiffCumul(sub, ses, opts)
            arguments
                sub {mustBeTextScalar}
                ses {mustBeTextScalar}
                opts.taus double = [2*ones(1,30) 10*ones(1,24)] % ordered per NIfTI
                opts.time0 double = 0
                opts.tag string {mustBeTextScalar} = "-start"
                opts.tag0 string {mustBeTextScalar} = "-start0"
                opts.folder_tag {mustBeTextScalar} = "-DynamicBMC"
                opts.v_tag {mustBeTextScalar} = "-BMC-LM-00-dynamic_mc0"
                opts.tracer {mustBeTextScalar} = "unknown"
                opts.recon_params mlsiemens.IReconParams = mlsiemens.BrainMoCoParams2()
            end
            ses_path = fullfile(getenv("SINGULARITY_HOME"), getenv("PROJECT_FOLDER"), "sourcedata", sub, ses);
            starts = cumsum(opts.taus) - opts.taus + opts.time0;
            M = length(opts.taus);
            img = mlsiemens.BrainMoCo2.zeros(opts.recon_params, dim4=M);

            % reverse-order time-averages;
            % time-averages of activity -> cumulative time-integrals of activity ~ cumulative events
            reversed_taus = flip(opts.taus);
            for taui = 1:M
                tagged = opts.tag+starts(M-taui+1);
                cumpath = fullfile(getenv("SINGULARITY_HOME"), ...
                    getenv("PROJECT_FOLDER"), "sourcedata", sub, ses, this.lm_prefix+tagged+opts.folder_tag);             
                v_fqfn = fullfile(cumpath, this.lm_prefix+tagged+"-BMC-LM-00-dynamic_mc0_000_000.v");
                if isempty(v_fqfn)
                    continue
                end
                alpha_avgt = mlsiemens.BrainMoCo2.vread(v_fqfn);
                interval_T = sum(reversed_taus(1:taui));
                img(:,:,:,taui) = interval_T*alpha_avgt;
                % cumul time-integral of mlsiemens.BrainMoCo2.vread(v_fqfn); 
                % ..., T_g*\bar{gamma}, T_b*\bar{beta}, T_a*\bar{alpha}; so time is reversed
            end

            % aufbau ifc with cumulative time-integrals of activity
            fileprefix = sub+"_"+ses+"_trc-"+opts.tracer+"_proc-"+stackstr(use_dashes=true);
            proto = mlsiemens.BrainMoCo2.ic_prototype( ...
                v_fqfn=mlsiemens.BrainMoCo2.find_v_prototype( ...
                    ses_path, lm_prefix="lm*", tag=opts.tag, folder_tag=opts.folder_tag), ...
                recon_params=opts.recon_params);
            ifc = proto.imagingFormat;
            ifc.img = img;
            ifc.filepath = ses_path;
            ifc.fileprefix = fileprefix+"-time-reversed-cumul-intt-at";
            ifc.save();

            % differentiate cumulative time-integrals of activity;
            % reverse-order times, again
            ic = mlfourd.ImagingContext2(ifc);
            ic = mlsiemens.BrainMoCo2.diff_cumul(ic, taus=flip(opts.taus));
            ic = flip(ic, 4); 
            ic.fileprefix = fileprefix;
            ic.save();
        end
        
        function ic = createNiftiMovingAvgRepair(sub, ses, opts)
            arguments
                sub {mustBeTextScalar}
                ses {mustBeTextScalar}
                opts.taus double = 10*ones(1,11) % ordered per NIfTI, for easy testing
                opts.tag string {mustBeTextScalar} = "-start"
                opts.tag0 string {mustBeTextScalar} = "-start0"
                opts.folder_tag {mustBeTextScalar} = "-DynamicBMC"
                opts.v_tag {mustBeTextScalar} = "-BMC-LM-00-dynamic_mc0"
                opts.tracer {mustBeTextScalar} = "unknown"
                opts.starts double = []
                opts.lm_prefix {mustBeTextScalar} = "lm-trc"
                opts.source_lm_path {mustBeFolder}
                opts.dt double {mustBeInteger} = 1
                opts.recon_params mlsiemens.IReconParams = mlsiemens.BrainMoCoParams2()
            end
            import mlsiemens.BrainMoCo2
            ses_path = fullfile(getenv("SINGULARITY_HOME"), getenv("PROJECT_FOLDER"), "sourcedata", sub, ses);
            [starts,taus] = BrainMoCo2.expand_starts(opts.starts, opts.taus, dt=opts.dt);

            % load ic with missing frames
            fileprefix = sub+"_"+ses+"_trc-"+opts.tracer+"_proc-"+stackstr(use_dashes=true);
            ic = mlfourd.ImagingContext2( ...
                fullfile(ses_path, strcat(fileprefix, ".nii.gz")));
            ifc = ic.imagingFormat;
            ic_avgxyz = ic.volumeAveraged();
            select_missing = asrow(ic_avgxyz.imagingFormat.img < eps);

            % activity 
            tag = opts.tag;
            img = ifc.img;
            j = ifc.json_metadata;
            timesMid = j.timesMid;
            if isnan(timesMid(1))
                timesMid(1) = taus(1)/2;
            end
            assert(length(timesMid) == length(select_missing))
            for ti = 2:length(select_missing) % ignore empty first frame
                if ~select_missing(ti); continue; end                
                try
                    tau = taus(mod(ti, length(taus)));
                    assert(isnan(timesMid(ti)))
                    timesMid(ti) = timesMid(ti-1) + tau/2;
                    this = BrainMoCo2.create_tagged(source_lm_path, tag="-repair"+tag, starts=starts(ti)); 
                    lmframes = starts(ti)+":"+tau;
                    ic_single = this.build_single(LMFrames=lmframes, tracer=opts.tracer, tag="-repair"+tag, starts=starts(ti));
                catch ME
                    handwarning(ME)
                end
                img(:,:,:,ti) = ic_single.imagingFormat.img;
            end
            ifc.img = img;
            ifc.json_metadata.timesMid = timesMid;
            clear img;            

            % aufbau repaired ifc
            movefile(ic.fqfn, ic.fqfp+"-bak.nii.gz")
            ifc.save();
        end

        function ic = createNiftiMovingAvgFrames(sub, ses, opts)
            arguments
                sub {mustBeTextScalar}
                ses {mustBeTextScalar}
                opts.taus double = 10*ones(1,11) % ordered per NIfTI, for easy testing
                opts.tag string {mustBeTextScalar} = "-start"
                opts.tag0 string {mustBeTextScalar} = "-start0"
                opts.folder_tag {mustBeTextScalar} = "-DynamicBMC"
                opts.v_tag {mustBeTextScalar} = "-BMC-LM-00-dynamic_mc0"
                opts.tracer {mustBeTextScalar} = "unknown"
                opts.starts double = []
                opts.coarsening_time double = 3600 % sec
                opts.lm_prefix {mustBeTextScalar} = "lm-trc"
                opts.time_delay double {mustBeInteger} = 0
                opts.dt double {mustBeInteger} = 1
                opts.recon_params mlsiemens.IReconParams = mlsiemens.BrainMoCoParams2()
            end
            import mlsiemens.BrainMoCo2

            ses_path = fullfile(getenv("SINGULARITY_HOME"), getenv("PROJECT_FOLDER"), "sourcedata", sub, ses);            
            [starts,taus] = BrainMoCo2.expand_starts(opts.starts, opts.taus, dt=opts.dt);
            M = length(starts);
            N = length(taus);

            % use coarsening_time to reduce total number of frames
            if opts.coarsening_time < sum(opts.taus) - opts.taus(end)/2
                copts = namedargs2cell(opts);
                ic = BrainMoCo2.createNiftiMovingAvgFramesReduced(sub, ses, copts{:});
                return
            end

            % activity 
            fileprefix = sub+"_"+ses+"_trc-"+opts.tracer+"_proc-delay"+opts.time_delay+"-"+stackstr(use_dashes=true);  
            proto = mlsiemens.BrainMoCo2.ic_prototype( ...
                v_fqfn=mlsiemens.BrainMoCo2.find_v_prototype( ...
                    ses_path, lm_prefix=opts.lm_prefix, tag=opts.tag, folder_tag=opts.folder_tag), ...
                recon_params=opts.recon_params);
            ifc = proto.imagingFormat;
            img = mlsiemens.BrainMoCo2.zeros(opts.recon_params, dim4=M*N);
            timesMidN = cumsum(taus) - taus/2;
            timesMidMN = NaN(1, M*N);
            for n = 1:N
                for m = 1:M
                    try
                        lmtag = opts.tag+starts(m);
                        lmtagpath = fullfile(getenv("SINGULARITY_HOME"), ...
                            getenv("PROJECT_FOLDER"), "sourcedata", sub, ses, opts.lm_prefix+lmtag+opts.folder_tag);    
    
                        v_fqfn = mglob( ...
                            fullfile(lmtagpath, sprintf("%s%s-BMC-LM-00-dynamic_mc%i_*_*.v", opts.lm_prefix, lmtag, n-1)));
                        if isempty(v_fqfn)
                            continue
                        end
                        v_fqfn = v_fqfn(1);
                        if ~isfile(v_fqfn)
                            continue
                        end

                        iidx = m + (n-1)*M;
                        img(:,:,:,iidx) = single(BrainMoCo2.vread(v_fqfn)); % [\bar{alpha}, \bar{beta}, \bar{gamma}, ...]
                        timesMidMN(iidx) = starts(m) + timesMidN(n);
                    catch ME
                        fprintf("%s: %s m->%g, n->%g\n", stackstr(), ME.message, m, n);
                    end
                end
            end
            ifc.img = img;
            clear img;

            % aufbau ifc and ic with cumulative time-integrals of activity
            ifc.filepath = ses_path;
            ifc.fileprefix = fileprefix;
            js = struct( ...
                "starts", asrow(starts), ...
                "taus", asrow(taus), ...
                "timesMid", asrow(timesMidMN));
            ifc.addJsonMetadata(js)
            ifc.save();
            ic = mlfourd.ImagingContext2(ifc);
        end

        function ic = createNiftiMovingAvgFrames2(sub, ses, opts)
            %% splits the NIfTI into two parts to half memory requirements;
            %  returns ic1 only, the first half of time series

            arguments
                sub {mustBeTextScalar}
                ses {mustBeTextScalar}
                opts.taus double = 10*ones(1,11) % ordered per NIfTI, for easy testing
                opts.tag string {mustBeTextScalar} = "-start"
                opts.tag0 string {mustBeTextScalar} = "-start0"
                opts.folder_tag {mustBeTextScalar} = "-DynamicBMC"
                opts.v_tag {mustBeTextScalar} = "-BMC-LM-00-dynamic_mc0"
                opts.tracer {mustBeTextScalar} = "unknown"
                opts.starts double = []
                opts.lm_prefix {mustBeTextScalar} = "lm-trc"
                opts.time_delay double {mustBeInteger} = 0
                opts.dt double {mustBeInteger} = 1
                opts.recon_params mlsiemens.IReconParams = mlsiemens.BrainMoCoParams2()
            end
            import mlsiemens.BrainMoCo2

            ses_path = fullfile(getenv("SINGULARITY_HOME"), getenv("PROJECT_FOLDER"), "sourcedata", sub, ses);
            [starts,taus] = BrainMoCo2.expand_starts(opts.starts, opts.taus, dt=opts.dt);
            M = length(starts);
            N = length(taus);
            N1 = ceil(N/2);
            N2 = N - N1;
            fileprefix = sub+"_"+ses+"_trc-"+opts.tracer+"_proc-delay"+opts.time_delay+"-"+stackstr(use_dashes=true);
            proto = mlsiemens.BrainMoCo2.ic_prototype( ...
                v_fqfn=mlsiemens.BrainMoCo2.find_v_prototype( ...
                    ses_path, lm_prefix=opts.lm_prefix, tag=opts.tag, folder_tag=opts.folder_tag), ...
                recon_params=opts.recon_params);

            % activity part 1
            ifc = proto.imagingFormat;
            img = mlsiemens.BrainMoCo2.zeros(opts.recon_params, dim4=M*N1);
            cumtaus = cumsum(taus);
            timesMidN1 = cumtaus(1:N1) - taus/2;
            timesMidMN1 = NaN(1, M*N1);
            for m = 1:M
                for n = 1:N1
                    try
                        lmtag = opts.tag+starts(m);
                        lmtagpath = fullfile(getenv("SINGULARITY_HOME"), ...
                            getenv("PROJECT_FOLDER"), "sourcedata", sub, ses, opts.lm_prefix+lmtag+opts.folder_tag);    
    
                        v_fqfn = mglob( ...
                            fullfile(lmtagpath, sprintf("%s%s-BMC-LM-00-dynamic_mc%i_*_*.v", opts.lm_prefix, lmtag, n-1)));
                        if isempty(v_fqfn)
                            continue
                        end
                        v_fqfn = v_fqfn(1);
                        if ~isfile(v_fqfn)
                            continue
                        end
    
                        iidx = m + (n-1)*M;
                        img(:,:,:,iidx) = single(BrainMoCo2.vread(v_fqfn)); % [\bar{alpha}, \bar{beta}, \bar{gamma}, ...]
                        timesMidMN1(iidx) = starts(m) + timesMidN1(n);
                    catch ME
                        fprintf("%s: %s m->%g, n->%g\n", stackstr(), ME.message, m, n);
                    end
                end
            end
            ifc.img = img;
            clear img;

            % aufbau ifc with cumulative time-integrals of activity
            ifc.filepath = ses_path;
            ifc.fileprefix = fileprefix + "-times" + timesMidMN1(1) + "-" + timesMidMN1(end);
            js = struct( ...
                "starts", asrow(starts), ...
                "taus", asrow(taus(1:N1)), ...
                "timesMid", asrow(timesMidMN1));
            ifc.addJsonMetadata(js)
            ifc.save();
            clear ifc;

            % activity part 2
            ifc = proto.imagingFormat;
            img = mlsiemens.BrainMoCo2.zeros(opts.recon_params, dim4=M*N2);
            timesMidN2 = cumtaus(N1+1:N) - taus/2;
            timesMidMN2 = NaN(1, M*N2);
            for m = 1:M
                for n = N1+1:N2
                    try
                        lmtag = opts.tag+starts(m);
                        lmtagpath = fullfile(getenv("SINGULARITY_HOME"), ...
                            getenv("PROJECT_FOLDER"), "sourcedata", sub, ses, opts.lm_prefix+lmtag+opts.folder_tag);    
    
                        v_fqfn = mglob( ...
                            fullfile(lmtagpath, sprintf("%s%s-BMC-LM-00-dynamic_mc%i_*_*.v", opts.lm_prefix, lmtag, N1+n-1)));
                        if isempty(v_fqfn)
                            continue
                        end
                        v_fqfn = v_fqfn(1);
                        if ~isfile(v_fqfn)
                            continue
                        end
    
                        iidx = m + (n-1)*M;
                        img(:,:,:,iidx) = single(BrainMoCo2.vread(v_fqfn)); % [\bar{alpha}, \bar{beta}, \bar{gamma}, ...]
                        timesMidMN2(iidx) = starts(m) + timesMidN2(n);
                    catch ME
                        fprintf("%s: %s m->%g, n->%g\n", stackstr(), ME.message, m, n);
                    end
                end
            end
            ifc.img = img;
            clear img;

            % aufbau ifc with cumulative time-integrals of activity
            ifc.filepath = ses_path;
            ifc.fileprefix = fileprefix + "-times" + timesMidMN2(1) + "-" + timesMidMN2(end);
            js = struct( ...
                "starts", asrow(starts), ...
                "taus", asrow(taus(N1+1:N)), ...
                "timesMid", asrow(timesMidMN2));
            ifc.addJsonMetadata(js)
            ifc.save();
            clear ifc;

            ic = []; % respecting memory limits
        end

        function ic = createNiftiMovingAvgFramesReduced(sub, ses, opts)
            %% splits the NIfTI into two parts to half memory requirements;
            %  returns ic1 only, the first half of time series

            arguments
                sub {mustBeTextScalar}
                ses {mustBeTextScalar}
                opts.taus double = 10*ones(1,359) % ordered per NIfTI, for easy testing
                opts.tag string {mustBeTextScalar} = "-start"
                opts.tag0 string {mustBeTextScalar} = "-start0"
                opts.folder_tag {mustBeTextScalar} = "-DynamicBMC"
                opts.v_tag {mustBeTextScalar} = "-BMC-LM-00-dynamic_mc0"
                opts.tracer {mustBeTextScalar} = "unknown"
                opts.starts double = []
                opts.coarsening_time double = 3600 % sec
                opts.lm_prefix {mustBeTextScalar} = "lm-trc"
                opts.time_delay double {mustBeInteger} = 0
                opts.dt double {mustBeInteger} = 1
                opts.recon_params mlsiemens.IReconParams = mlsiemens.BrainMoCoParams2()
            end
            import mlsiemens.BrainMoCo2

            ses_path = fullfile(getenv("SINGULARITY_HOME"), getenv("PROJECT_FOLDER"), "sourcedata", sub, ses);
            [starts,taus] = BrainMoCo2.expand_starts(opts.starts, opts.taus, dt=opts.dt);
            M = length(starts);
            N = length(taus);
            cumtaus = cumsum(taus);
            N1 = mlsiemens.BrainMoCo2.coarsening_index(taus, coarsening_time=opts.coarsening_time) - 1;
            N2 = N - N1;
            fileprefix = sub+"_"+ses+"_trc-"+opts.tracer+"_proc-delay"+opts.time_delay+"-"+stackstr(use_dashes=true);             
            proto = mlsiemens.BrainMoCo2.ic_prototype( ...
                v_fqfn=mlsiemens.BrainMoCo2.find_v_prototype( ...
                    ses_path, lm_prefix=opts.lm_prefix, tag=opts.tag, folder_tag=opts.folder_tag), ...
                recon_params=opts.recon_params);

            % activity part 1
            ifc = proto.imagingFormat;
            img = mlsiemens.BrainMoCo2.zeros(opts.recon_params, dim4=M*N1);
            timesMidN1 = cumtaus(1:N1) - taus(1:N1)/2;
            timesMidMN1 = NaN(1, M*N1);
            for n = 1:N1
                for m = 1:M
                    try
                        lmtag = opts.tag+starts(m);
                        lmtagpath = fullfile(getenv("SINGULARITY_HOME"), ...
                            getenv("PROJECT_FOLDER"), "sourcedata", sub, ses, opts.lm_prefix+lmtag+opts.folder_tag);
    
                        v_fqfn = mglob( ...
                            fullfile(lmtagpath, sprintf("%s%s-BMC-LM-00-dynamic_mc%i_*_*.v", opts.lm_prefix, lmtag, n-1)));
                        if isempty(v_fqfn)
                            continue
                        end
                        v_fqfn = v_fqfn(1);
                        if ~isfile(v_fqfn)
                            continue
                        end
    
                        iidx = m + (n-1)*M;
                        img(:,:,:,iidx) = single(BrainMoCo2.vread(v_fqfn)); % [\bar{alpha}, \bar{beta}, \bar{gamma}, ...]
                        timesMidMN1(iidx) = starts(m) + timesMidN1(n);
                    catch ME
                        fprintf("%s: %s m->%g, n->%g\n", stackstr(), ME.message, m, n);
                    end
                end
            end
            ifc.img = img;
            clear img;

            % aufbau ifc with cumulative time-integrals of activity
            ifc.filepath = ses_path;
            timesMidMN1_nonan = timesMidMN1(~isnan(timesMidMN1));
            ifc.fileprefix = fileprefix + "-times" + timesMidMN1(1) + "-" + timesMidMN1_nonan(end);
            js = struct( ...
                "starts", asrow(starts), ...
                "taus", asrow(taus(1:N1)), ...
                "timesMid", asrow(timesMidMN1));
            ifc.addJsonMetadata(js)
            ifc.save();
            clear ifc;

            % activity part 2
            starts = opts.coarsening_time;
            M2 = 1; % the "reduction"
            ifc = proto.imagingFormat;
            img = mlsiemens.BrainMoCo2.zeros(opts.recon_params, dim4=M2*N2);
            timesMidN2 = cumtaus(N1+1:N) - taus(N1+1:N)/2;
            timesMidMN2 = NaN(1, M2*N2);
            for n = N1+1:N2
                for m = 1:M2
                    try
                        lmtag = opts.tag+starts(m);
                        lmtagpath = fullfile(getenv("SINGULARITY_HOME"), ...
                            getenv("PROJECT_FOLDER"), "sourcedata", sub, ses, opts.lm_prefix+lmtag+opts.folder_tag);    
    
                        v_fqfn = mglob( ...
                            fullfile(lmtagpath, sprintf("%s%s-BMC-LM-00-dynamic_mc%i_*_*.v", opts.lm_prefix, lmtag, N1+n-1)));
                        if isempty(v_fqfn)
                            continue
                        end
                        v_fqfn = v_fqfn(1);
                        if ~isfile(v_fqfn)
                            continue
                        end
    
                        iidx = m + (n-1)*M2;
                        img(:,:,:,iidx) = single(BrainMoCo2.vread(v_fqfn)); % [\bar{alpha}, \bar{beta}, \bar{gamma}, ...]
                        timesMidMN2(iidx) = timesMidN2(n);
                    catch ME
                        fprintf("%s: %s m->%g, n->%g\n", stackstr(), ME.message, m, n);
                    end
                end
            end
            ifc.img = img;
            clear img;

            % aufbau ifc with cumulative time-integrals of activity
            ifc.filepath = ses_path;
            timesMidMN2_nonan = timesMidMN2(~isnan(timesMidMN2));
            try
                % prone to bugs
                ifc.fileprefix = fileprefix + "-times" + timesMidMN2_nonan(1) + "-" + timesMidMN2_nonan(end);
            catch ME
                handwarning(ME)
                ifc.fileprefix = fileprefix + "_" + stackstr() + "_" + strrep(ME.message, ":", "_");
            end
            js = struct( ...
                "starts", asrow(starts(1:M2)), ...
                "taus", asrow(taus(N1+1:N)), ...
                "timesMid", asrow(timesMidMN2));
            ifc.addJsonMetadata(js)
            ifc.save();
            clear ifc;

            ic = []; % respecting memory limits
        end

        function ic = createNiftiStatic(sub, ses, opts)
            %% requires previously generated results from e7

            arguments
                sub {mustBeTextScalar}
                ses {mustBeTextScalar}
                opts.tag {mustBeTextScalar} = "-simple"
                opts.folder_tag {mustBeTextScalar} = "-StaticBMC"
                opts.v_tag {mustBeTextScalar} = "-BMC-LM-00-ac_mc"
                opts.tracer {mustBeTextScalar} = "unknown"
                opts.lm_prefix {mustBeTextScalar} = "lm-trc"
                opts.time_delay double = 0
                opts.starts double {mustBeScalarOrEmpty} = 0
                opts.recon_params mlsiemens.IReconParams = mlsiemens.BrainMoCoParams2()
            end
            tagged = opts.tag + opts.starts;
            ses_path = fullfile(getenv("SINGULARITY_HOME"), getenv("PROJECT_FOLDER"), "sourcedata", sub, ses);  
            fileprefix = sub+"_"+ses+"_trc-"+opts.tracer+"_proc-delay"+opts.time_delay+"-"+stackstr(use_dashes=true)+"-"+opts.tag; 

            % activity; a single e7 image, so its header describes the frame too.
            % No image is an error:  saving zeros would pass for a recon.
            lmtagpath = fullfile(getenv("SINGULARITY_HOME"), ...
                getenv("PROJECT_FOLDER"), "sourcedata", sub, ses, opts.lm_prefix+tagged+opts.folder_tag);
            v_fqfn = mglob( ...
                fullfile(lmtagpath, sprintf("%s%s-BMC-LM-00-ac_mc_*_*.v", opts.lm_prefix, tagged)));
            if isempty(v_fqfn)
                error("mlsiemens:FileNotFoundError", "%s: no ac_mc image in %s", stackstr(), lmtagpath)
            end
            v_fqfn = v_fqfn(1);
            proto = mlsiemens.BrainMoCo2.ic_prototype( ...
                v_fqfn=v_fqfn, recon_params=opts.recon_params, include_frame=true);
            ifc = proto.imagingFormat;
            ifc.img = single(mlsiemens.BrainMoCo2.vread(v_fqfn));

            % aufbau ifc with cumulative time-integrals of activity
            ifc.filepath = ses_path;
            ifc.fileprefix = fileprefix;
            ifc.save();
            ic = mlfourd.ImagingContext2(ifc);
        end

        function ic = createNiftiSimple(sub, ses, opts)
            %% requires previously generated results from e7

            arguments
                sub {mustBeTextScalar}
                ses {mustBeTextScalar}
                opts.taus double = [3*ones(1,23) 5*ones(1,6) 10*ones(1,8) 30*ones(1,4)] % ordered per NIfTI, for easy testing
                opts.tag {mustBeTextScalar} = "-simple0"
                opts.folder_tag {mustBeTextScalar} = "-DynamicBMC"
                opts.v_tag {mustBeTextScalar} = "-BMC-LM-00-dynamic_mc0"
                opts.tracer {mustBeTextScalar} = "unknown"
                opts.lm_prefix {mustBeTextScalar} = "lm-trc"
                opts.time_delay double = 0  % unused, but accomodates interface for create*
                opts.starts double {mustBeScalarOrEmpty} = 0  % unused, but accomodates interface for create*
                opts.recon_params mlsiemens.IReconParams = mlsiemens.BrainMoCoParams2()
            end
            tagged = opts.tag + opts.starts;
            ses_path = fullfile(getenv("SINGULARITY_HOME"), getenv("PROJECT_FOLDER"), "sourcedata", sub, ses);            
            taus = opts.taus;
            N = length(taus);

            % activity 
            fileprefix = sub+"_"+ses+"_trc-"+opts.tracer+"_proc-"+stackstr(use_dashes=true)+"-"+opts.tag;
            proto = mlsiemens.BrainMoCo2.ic_prototype( ...
                v_fqfn=mlsiemens.BrainMoCo2.find_v_prototype( ...
                    ses_path, lm_prefix=opts.lm_prefix, tag=opts.tag, folder_tag=opts.folder_tag), ...
                recon_params=opts.recon_params);
            ifc = proto.imagingFormat;
            img = mlsiemens.BrainMoCo2.zeros(opts.recon_params, dim4=N);
            timesMid = cumsum(taus) - taus/2;
            frames_read = false(1, N);  % a frame without its e7 image stays zeros; record which
            for n = N:-1:1
                try
                    lmtagpath = fullfile(getenv("SINGULARITY_HOME"), ...
                        getenv("PROJECT_FOLDER"), "sourcedata", sub, ses, opts.lm_prefix+tagged+opts.folder_tag);    

                    v_fqfn = mglob( ...
                        fullfile(lmtagpath, sprintf("%s%s-BMC-LM-00-dynamic_mc%i_*_*.v", opts.lm_prefix, tagged, n-1)));
                    if isempty(v_fqfn)
                        %img(:,:,:,n) = img(:,:,:,n+1);
                        continue
                    end
                    v_fqfn = v_fqfn(1);
                    if ~isfile(v_fqfn)
                        %img(:,:,:,n) = img(:,:,:,n+1);
                        continue
                    end

                    img(:,:,:,n) = single(mlsiemens.BrainMoCo2.vread(v_fqfn));
                    frames_read(n) = true;
                catch ME
                    fprintf("%s: %s n->%g\n", stackstr(), ME.message, n);
                end
            end

            ifc.img = img;
            clear img;

            % aufbau ifc with cumulative time-integrals of activity;
            % BIDS-PET frame timing, seconds from listmode start (frames begin at opts.starts)
            ifc.filepath = ses_path;
            ifc.fileprefix = fileprefix;
            js = struct( ...
                "taus", asrow(taus), ...
                "timesMid", asrow(timesMid), ...
                "FrameTimesStart", asrow(opts.starts + cumsum(taus) - taus), ...
                "FrameDuration", asrow(taus), ...
                "FramesRead", asrow(frames_read));
            ifc.addJsonMetadata(js)
            ifc.save();
            ic = mlfourd.ImagingContext2(ifc);
        end    

        function this = create_co(source_lm_path)
            this = mlsiemens.BrainMoCo2.create_moving_average( ...
                source_lm_path, ...
                taus=10*ones(1,29), ...
                tracer="co");
        end
        function this = create_fdg(source_lm_path)
            this = mlsiemens.BrainMoCo2.create_moving_average( ...
                source_lm_path, ...
                taus=10*ones(1,359), ...
                tracer="fdg");
        end
        function this = create_fdg_phantom(source_lm_path, opts)
            %% [18F]FDG phantom, e.g., a cross-calibration bottle.
            %  Moving averages:  frames opts.taus from each of opts.starts, for stability and
            %      count-rate checks; tags "-start<n>".
            %  Static (opts.static_tau > 0):  one frame [time_delay, time_delay + static_tau] s,
            %      for cross-calibration against well-counter assays; tag "-static".
            %  opts.clean:  afterwards, build_clean() removes the listmode copies made per tag.
            %  opts.nifti_only:  skip e7; rebuild NIfTI products from existing e7 images.
            %  The listmode must span max(starts) + sum(taus) and static_tau, e.g., 305 s for
            %  sub-108293's bottle of 2021-04-21.  Defaults reproduce the former moving averages only.

            arguments
                source_lm_path {mustBeFolder}
                opts.taus double = 10*ones(1,29)
                opts.starts double = 0:9
                opts.time_delay double {mustBeInteger} = 0
                opts.do_moving_average logical = true
                opts.static_tau double {mustBeInteger, mustBeNonnegative} = 0
                opts.clean logical = false
                opts.nifti_only logical = false
            end
            import mlsiemens.BrainMoCo2

            this = [];
            if opts.do_moving_average
                try
                    this = BrainMoCo2.create_moving_average( ...
                        source_lm_path, ...
                        taus=opts.taus, ...
                        tracer="fdg", ...
                        starts=opts.starts, ...
                        time_delay=opts.time_delay, ...
                        nifti_only=opts.nifti_only);
                catch ME
                    handwarning(ME)
                end
            end
            if opts.static_tau > 0
                try
                    this = BrainMoCo2.create_simple( ...
                        source_lm_path, ...
                        tag="-static", ...
                        taus=opts.static_tau, ...
                        starts=opts.time_delay, ...
                        expand_starts=false, ...
                        tracer="fdg", ...
                        nifti_only=opts.nifti_only);
                    ss = split(source_lm_path, filesep);
                    pet_path = fullfile(myfileparts(source_lm_path), "pet");
                    ensuredir(pet_path);
                    BrainMoCo2.deliver_products( ...
                        ss(contains(ss, "sub-")), ss(contains(ss, "ses-")), source_pet_path=pet_path);
                catch ME
                    handwarning(ME)
                end
            end
            if opts.clean
                bmc = BrainMoCo2(source_lm_path=source_lm_path);
                bmc.build_clean();
            end
        end
        function this = create_ho(source_lm_path)
            this = mlsiemens.BrainMoCo2.create_moving_average( ...
                source_lm_path, ...
                taus=10*ones(1,11), ...
                tracer="ho");
        end  
        function this = create_oo(source_lm_path)
            this = mlsiemens.BrainMoCo2.create_moving_average( ...
                source_lm_path, ...
                taus=10*ones(1,11), ...
                tracer="oo");
        end     

        function this = create_moving_average(source_lm_path, opts)
            %%
            %  time_delay:  for JSRecon12 parameter LMFrames time_delay:tau1,tau2,...
            %  nifti_only:  skip e7 compute operations

            arguments
                source_lm_path {mustBeFolder}
                opts.tag {mustBeTextScalar} = "-start"
                opts.taus double = 10*ones(1,11)
                opts.time_delay double {mustBeInteger} = 0
                opts.dt double {mustBeInteger} = 1
                opts.starts double = []
                opts.coarsening_time double = 3600 % sec; frames after this time are coarsened for throughput speed
                opts.tracer {mustBeTextScalar}
                opts.nifti_only logical = false
                opts.do_jsr logical = false
                opts.do_bmc logical = true
                opts.recon_params mlsiemens.IReconParams = mlsiemens.BrainMoCoParams2()
            end
            import mlsiemens.BrainMoCo2

            [starts,taus] = BrainMoCo2.expand_starts(opts.starts, opts.taus, time_delay=opts.time_delay, dt = opts.dt);

            if ~opts.nifti_only
                this = BrainMoCo2.create_v_moving_average( ...
                    source_lm_path, ...
                    tag=opts.tag, ...
                    taus=taus, ...
                    starts=starts, ...
                    coarsening_time=opts.coarsening_time, ...
                    tracer=opts.tracer, ...
                    do_jsr=opts.do_jsr, ...
                    do_bmc=opts.do_bmc);
                opts.recon_params = this.recon_params;
            else
                this = BrainMoCo2(source_lm_path=source_lm_path);
                this.recon_params = opts.recon_params;
            end

            try
                % if exception thrown, continue with ongoing create_v_moving_average requests of client
                ss = split(source_lm_path, filesep);
                sub = ss(contains(ss, "sub-"));
                ses = ss(contains(ss, "ses-"));
                lm_prefix = mybasename(source_lm_path);
                mlsiemens.BrainMoCo2.createNiftiStatic( ...
                    sub{1}, ses{1}, ...
                    tag=opts.tag, ...
                    tracer=opts.tracer, ...
                    lm_prefix=lm_prefix, ...
                    time_delay=opts.time_delay, ...
                    starts=starts(1), ...
                    recon_params=opts.recon_params);
                mlsiemens.BrainMoCo2.createNiftiMovingAvgFrames( ...
                    sub{1}, ses{1}, ...
                    tag=opts.tag, ...
                    tag0=opts.tag+starts(1), ...
                    taus=taus, ...
                    tracer=opts.tracer, ...
                    lm_prefix=lm_prefix, ...
                    time_delay=opts.time_delay, ...
                    dt=opts.dt, ...
                    starts=starts, ...
                    coarsening_time=opts.coarsening_time, ...
                    recon_params=opts.recon_params);

                source_pet_path = fullfile(myfileparts(source_lm_path), "pet");
                ensuredir(source_pet_path);
                mlsiemens.BrainMoCo2.deliver_products(sub{1}, ses{1}, source_pet_path=source_pet_path);
            catch ME
                handwarning(ME)
            end
        end

        function this = create_simple(source_lm_path, opts)
            arguments
                source_lm_path {mustBeFolder}
                opts.tag {mustBeTextScalar} = "-simple"
                opts.taus double = [3*ones(1,23) 5*ones(1,6) 10*ones(1,8) 30*ones(1,4)]
                opts.time_delay double {mustBeInteger} = 0
                opts.dt double {mustBeInteger} = 1
                opts.starts double = []
                opts.tracer {mustBeTextScalar}
                opts.nifti_only logical = false
                opts.expand_starts logical = true
                opts.res {mustBeInteger} = 440
                opts.fbp {mustBeInteger} = 0
                opts.psf {mustBeInteger} = 1
                opts.tof {mustBeInteger} = 1
                opts.iter {mustBeInteger} = 4
                opts.nac_flag {mustBeInteger} = 0
                opts.abs_flag {mustBeInteger} = 1
                opts.recon_params mlsiemens.IReconParams = mlsiemens.BrainMoCoParams2()
            end
            import mlsiemens.BrainMoCo2

            if opts.expand_starts
                [starts,taus] = BrainMoCo2.expand_starts(opts.starts, opts.taus, time_delay=opts.time_delay, dt=opts.dt);
            else
                starts = opts.starts;
                taus = opts.taus;
            end

            if ~opts.nifti_only
                this = BrainMoCo2.create_v( ...
                    source_lm_path, ...
                    tag=opts.tag, ...
                    taus=taus, ...
                    starts=starts, ...
                    tracer=opts.tracer, ...
                    res=opts.res, ...
                    fbp=opts.fbp, ...
                    psf=opts.psf, ...
                    tof=opts.tof, ...
                    iter=opts.iter, ...
                    nac_flag=opts.nac_flag, ...
                    abs_flag=opts.abs_flag);
                opts.recon_params = this.recon_params;
            else
                this = BrainMoCo2(source_lm_path=source_lm_path);
                this.recon_params = opts.recon_params;
            end
            ss = split(source_lm_path, filesep);
            sub = ss(contains(ss, "sub-"));
            ses = ss(contains(ss, "ses-"));
            lm_prefix = mybasename(source_lm_path);
            mlsiemens.BrainMoCo2.createNiftiStatic( ...
                sub{1}, ses{1}, ...
                tag=opts.tag, ...
                tracer=opts.tracer, ...
                lm_prefix=lm_prefix, ...
                time_delay=opts.time_delay, ...
                starts=starts(1), ...
                recon_params=opts.recon_params);
            mlsiemens.BrainMoCo2.createNiftiSimple( ...
                sub{1}, ses{1}, ...
                tag=opts.tag, ...
                taus=taus, ...
                tracer=opts.tracer, ...
                lm_prefix=lm_prefix, ...
                time_delay=opts.time_delay, ...
                starts=starts, ...
                recon_params=opts.recon_params);
        end

        function create_simple_grid_search(source_lm_path, opts)
            arguments
                source_lm_path {mustBeFolder}
                opts.tag {mustBeTextScalar} = "-simple"
                opts.taus double = [3*ones(1,23) 5*ones(1,6) 10*ones(1,8) 30*ones(1,4)]
                opts.time_delay double {mustBeInteger} = 0
                opts.dt double {mustBeInteger} = 1
                opts.starts double = []
                opts.tracer {mustBeTextScalar}
                opts.nifti_only logical = false
                opts.expand_starts logical = true
            end
            tag_ = opts.tag;
            taus_ = opts.taus;
            time_delay_ = opts.time_delay;
            dt_ = opts.dt;
            starts_ = opts.starts;
            tracer_ = opts.tracer;
            nifti_only_ = opts.nifti_only;
            expand_starts_ = opts.expand_starts;

            import mlsiemens.BrainMoCo2

            iterations = [4,8,12,16];
            parfor i_ = 1:length(iterations)
                iter_ = iterations(i_);
            
                for res_ = 220 % [220, 440]
                    for fbp_ = 0:1
                        for psf_ = 0:1
                            for nac_flag_ = 0:1
                                for abs_flag_ = 0:1

                                    tag__ = sprintf( ...
                                        "%s-r%i-f%i-p%i-t1-i%i-n%i-a%i", ...
                                        tag_, res_, fbp_, psf_, iter_, nac_flag_, abs_flag_);
                                    BrainMoCo2.create_simple( ...
                                        source_lm_path, ...
                                        tag=tag__, ...
                                        taus=taus_, ...
                                        time_delay=time_delay_, ...
                                        dt=dt_, ...
                                        starts=starts_, ...
                                        tracer=tracer_, ...
                                        nifti_only=nifti_only_, ...
                                        expand_starts=expand_starts_, ...
                                        res=res_, ...
                                        fbp=fbp_, ...
                                        psf=psf_, ...
                                        iter=iter_, ...
                                        nac_flag=nac_flag_, ...
                                        abs_flag=abs_flag_);
                                end
                            end
                        end
                    end
                end

            end
        end

        function report = create_iteration_series(source_lm_path, opts)
            %% Reconstructs one scan at several iteration counts, with PSF modelling on and off,
            %  everything else as in production (TOF, 5 subsets, zoom 2 at res 440, no post-filter,
            %  absolute scatter), so that effective resolution and its convergence can be measured
            %  on vessels of a human scan, e.g., a [15O]CO scan.
            %
            %  For each (iter, psf) it calls create_simple() with tag "-i<II>p<P>-static", e.g.,
            %  "-i08p1-static", and frames opts.taus starting at opts.time_delay.  Each arm copies
            %  the listmode to <source_lm_path><tag><start> and leaves products named
            %  *_trc-<tracer>_proc-delay0-BrainMoCo2-createNiftiStatic-<tag>.nii.gz and
            %  *-createNiftiSimple-<tag>.nii.gz.  With the default single frame both are one image
            %  of that frame (the motion-corrected static and the one-frame dynamic); several
            %  opts.taus make the Simple product dynamic.
            %
            %  opts.iters:  iteration counts; 4 is production.
            %  opts.psfs:  1 = PSF modelling (production), 0 = none.
            %  opts.taus:  frame durations in s; the default is one 290-s frame.  The listmode
            %      must span the latest start + sum(taus).
            %  opts.starts:  window starts in s from the start of listmode; every (iter, psf) is
            %      reconstructed once per start, with frames opts.taus from that start.  Empty
            %      means the one window at opts.time_delay.
            %  opts.label:  the word that ends the tag; "static" by default.
            %  opts.tag_start:  put the start in the tag, "-i08p1-short-t020", so that products of
            %      different windows do not overwrite each other; default true for several starts.
            %  opts.n_proc:  arms reconstructed at once, each on its own pool worker; 1 runs them
            %      in sequence in the client.  The caller opens the pool, e.g., parpool(5).
            %  opts.deliver:  afterwards, deliver_products() gathers NIfTI, json and log into pet/.
            %  opts.clean:  afterwards, build_clean() removes the listmode copies made per arm.
            %  opts.nifti_only:  skip e7; rebuild NIfTI products from existing e7 images.
            %  opts.dry_run:  return the plan and reconstruct nothing.
            %
            %  Returns report, a table with one row per arm:  iter, psf, start, tag, status,
            %  message, seconds, corrections.  status is "not_run" (dry run, or the loop never
            %  reached the arm), "built" or "failed"; a failed arm does not stop the others.
            %  corrections is what e7 recorded as applied to the arm's image, read from the
            %  product's json, or "unmeasured" if that could not be read:  an image without
            %  attenuation or scatter correction is not on the scale of production.  Errors if
            %  no arm was built.

            arguments
                source_lm_path {mustBeFolder}
                opts.tracer {mustBeTextScalar} = "co"
                opts.iters double {mustBeInteger, mustBePositive} = [4 8 16]
                opts.psfs double {mustBeInteger} = [1 0]
                opts.taus double {mustBeInteger, mustBePositive} = 290
                opts.time_delay double {mustBeInteger, mustBeNonnegative} = 0
                opts.starts double {mustBeInteger, mustBeNonnegative} = []
                opts.label {mustBeTextScalar} = "static"
                opts.tag_start logical = []
                opts.res {mustBeInteger} = 440
                opts.n_proc double {mustBeInteger, mustBePositive} = 1
                opts.deliver logical = true
                opts.clean logical = false
                opts.nifti_only logical = false
                opts.dry_run logical = false
            end
            import mlsiemens.BrainMoCo2
            if ~all(ismember(opts.psfs, [0 1]))
                error("mlsiemens:ValueError", "%s: opts.psfs must be 0 or 1", stackstr())
            end
            ss = split(string(source_lm_path), filesep);
            sub = ss(contains(ss, "sub-"));
            ses = ss(contains(ss, "ses-"));
            if ~isscalar(sub) || ~isscalar(ses)
                error("mlsiemens:ValueError", ...
                    "%s: source_lm_path needs one sub-* and one ses-* folder", stackstr())
            end

            starts = unique(opts.starts, "stable");
            if isempty(starts)
                starts = opts.time_delay;
            end
            tag_start = opts.tag_start;
            if isempty(tag_start)
                tag_start = ~isscalar(starts);
            end
            if ~tag_start && ~isscalar(starts)
                error("mlsiemens:ValueError", ...
                    "%s: several starts need tag_start, or their products overwrite each other", stackstr())
            end
            if strlength(opts.label) == 0 || ~isempty(regexp(opts.label, "[^A-Za-z0-9]", "once"))
                error("mlsiemens:ValueError", "%s: opts.label must be letters and digits", stackstr())
            end

            [I, P, S] = ndgrid(unique(opts.iters, "stable"), unique(opts.psfs, "stable"), starts);
            iter = I(:);
            psf = P(:);
            start = S(:);
            N = numel(iter);
            tag = strings(N, 1);
            for r = 1:N
                tag(r) = sprintf("-i%02ip%i-%s", iter(r), psf(r), opts.label);
                if tag_start
                    tag(r) = tag(r) + sprintf("-t%03i", start(r));
                end
            end
            status = repmat("not_run", N, 1);
            message = strings(N, 1);
            seconds = nan(N, 1);
            corrections = repmat("unmeasured", N, 1);
            report = table(iter, psf, start, tag, status, message, seconds, corrections);
            if opts.dry_run
                return
            end

            % sliced copies for parfor; a table cannot be assigned by row on a worker
            taus_ = opts.taus;
            tracer_ = opts.tracer;
            nifti_only_ = opts.nifti_only;
            res_ = opts.res;
            workers = opts.n_proc * (opts.n_proc > 1);     % 0 runs the loop in the client
            parfor (r = 1:N, workers)
                t0 = tic;
                try
                    mlsiemens.BrainMoCo2.create_simple( ...
                        source_lm_path, ...
                        tag=tag(r), ...
                        taus=taus_, ...
                        starts=start(r), ...
                        expand_starts=false, ...
                        tracer=tracer_, ...
                        nifti_only=nifti_only_, ...
                        res=res_, ...
                        psf=psf(r), ...
                        iter=iter(r));
                    status(r) = "built";
                catch ME
                    status(r) = "failed";
                    message(r) = regexprep(string(ME.identifier) + ": " + string(ME.message), "\s+", " ");
                    handwarning(ME)
                end
                seconds(r) = toc(t0);
            end

            % what e7 says it applied, before deliver_products() moves the json to pet/
            ses_path = myfileparts(source_lm_path);
            for r = 1:N
                if status(r) == "built"
                    corrections(r) = BrainMoCo2.applied_corrections(ses_path, tag(r));
                end
            end
            report = table(iter, psf, start, tag, status, message, seconds, corrections);

            built = report.status == "built";
            if opts.deliver && any(built)
                try
                    pet_path = fullfile(myfileparts(source_lm_path), "pet");
                    ensuredir(pet_path);
                    BrainMoCo2.deliver_products(sub, ses, source_pet_path=pet_path);
                catch ME
                    handwarning(ME)
                end
            end
            if opts.clean
                bmc = BrainMoCo2(source_lm_path=source_lm_path);
                bmc.build_clean();
            end
            disp(report)
            if ~any(built)
                error("mlsiemens:RuntimeError", "%s: no arm of %i was built", stackstr(), N)
            end
        end

        function report = create_short_frame_series(source_lm_path, opts)
            %% Reconstructs a few short frames of one dynamic scan at several iteration counts,
            %  with PSF modelling on and off:  does the effective resolution of a frame depend on
            %  where it sits in the scan?  A 290-s static cannot say, because convergence of
            %  OSEM depends on counts and contrast, and those differ between a 10-s frame at the
            %  bolus peak and one in the tail.
            %
            %  Calls create_iteration_series() once per window in opts.starts; see there for the
            %  options not listed here, the report and the products.  Tags are
            %  "-i<II>p<P>-short-t<SSS>", e.g., "-i08p1-short-t020" for the window at 20 s, and
            %  the dynamic product is
            %  *_trc-<tracer>_proc-BrainMoCo2-createNiftiSimple-<tag>.nii.gz with one volume per
            %  frame of opts.taus; its json has FrameTimesStart in s from the start of listmode.
            %
            %  opts.starts:  window starts in s from the start of listmode, as for production
            %      frames made with time_delay 0.  Required:  bolus arrival differs by scan.
            %      E.g., for a bolus whose 10-s frame peaks at 15-25 s, [5 60] gives rise, peak
            %      and fall in the first window and three tail frames in the second.
            %  opts.taus:  frame durations in s in every window; default three 10-s frames.

            arguments
                source_lm_path {mustBeFolder}
                opts.starts double {mustBeInteger, mustBeNonnegative, mustBeNonempty}
                opts.tracer {mustBeTextScalar} = "ho"
                opts.iters double {mustBeInteger, mustBePositive} = [4 8 16]
                opts.psfs double {mustBeInteger} = [1 0]
                opts.taus double {mustBeInteger, mustBePositive} = [10 10 10]
                opts.res {mustBeInteger} = 440
                opts.n_proc double {mustBeInteger, mustBePositive} = 1
                opts.deliver logical = true
                opts.clean logical = false
                opts.nifti_only logical = false
                opts.dry_run logical = false
            end
            copts = namedargs2cell(opts);
            report = mlsiemens.BrainMoCo2.create_iteration_series( ...
                source_lm_path, copts{:}, label="short", tag_start=true);
        end

        function c = applied_corrections(ses_path, tag)
            %% The corrections e7 recorded for the Simple product of one arm, as one string;
            %  "unmeasured" if no json, or more than one, or no such field was found in
            %  ses_path or its pet/.  "none" if e7 recorded an empty list.

            arguments
                ses_path {mustBeTextScalar}
                tag {mustBeTextScalar}
            end
            c = "unmeasured";
            try
                g = [asrow(mglob(fullfile(ses_path, "*createNiftiSimple-" + tag + ".json"))), ...
                     asrow(mglob(fullfile(ses_path, "pet", "*createNiftiSimple-" + tag + ".json")))];
                if isempty(g)
                    return
                end
                js = jsondecode(fileread(g(1)));
                if ~isfield(js, "AppliedCorrections")
                    return
                end
                c = strtrim(strjoin(string(js.AppliedCorrections), ","));
                if strlength(c) == 0 || c == "{}"
                    c = "none";
                end
            catch ME
                handwarning(ME)
            end
        end

        function this = create_tagged(source_lm_path, opts)
            arguments
                source_lm_path string
                opts.tag string {mustBeTextScalar} = "-start"
                opts.starts double {mustBeScalarOrEmpty} = 0
            end

            source_lm_path_tagged = source_lm_path+opts.tag+opts.starts;
            if ~isfolder(source_lm_path_tagged)
                copyfile(source_lm_path, source_lm_path_tagged)
            end
            this = mlsiemens.BrainMoCo2(source_lm_path=source_lm_path_tagged);
        end

        function this = create_v(source_lm_path, opts)
            %% Args:
            % source_lm_path {mustBeFolder}
            % opts.tag {mustBeTextScalar} = "-simple"
            % opts.tag0 {mustBeTextScalar} = "-simple0"
            % opts.taus double = [3*ones(1,23) 5*ones(1,6) 10*ones(1,8) 30*ones(1,4)]
            % opts.starts double = 0
            % opts.tracer {mustBeTextScalar} = "unknown"
            % opts.do_jsr logical = false
            % opts.do_bmc logical = true
            % opts.res {mustBeInteger} = 440
            % opts.psf {mustBeInteger} = 1
            % opts.tof {mustBeInteger} = 1
            % opts.iter {mustBeInteger} = 4
            % opts.nac_flag {mustBeInteger} = 0
            % opts.abs_flag {mustBeInteger} = 1

            arguments
                source_lm_path {mustBeFolder}
                opts.tag {mustBeTextScalar} = "-simple"
                opts.tag0 {mustBeTextScalar} = "-simple0"
                opts.taus double = [3*ones(1,23) 5*ones(1,6) 10*ones(1,8) 30*ones(1,4)]
                opts.starts double = 0
                opts.tracer {mustBeTextScalar} = "unknown"
                opts.do_jsr logical = false
                opts.do_bmc logical = true
                opts.res {mustBeInteger} = 440
                opts.fbp {mustBeInteger} = 0
                opts.psf {mustBeInteger} = 1
                opts.tof {mustBeInteger} = 1
                opts.iter {mustBeInteger} = 4
                opts.nac_flag {mustBeInteger} = 0
                opts.abs_flag {mustBeInteger} = 1
            end

            import mlsiemens.BrainMoCo2
            
            try
                this = BrainMoCo2.create_tagged(source_lm_path, tag=opts.tag, starts=opts.starts); 
                [lmframes,skip] = BrainMoCo2.mat2lmframes(opts.taus, start=opts.starts);
                this.build_scan( ...
                    LMFrames=lmframes, ...
                    Skip=skip, ...
                    tracer=opts.tracer, ...
                    tag=opts.tag, ...
                    tag0=opts.tag0, ...
                    starts=opts.starts, ...
                    do_jsr=opts.do_jsr, ...
                    do_bmc=opts.do_bmc, ...
                    res=opts.res, ...
                    fbp=opts.fbp, ...
                    psf=opts.psf, ...
                    tof=opts.tof, ...
                    iter=opts.iter, ...
                    nac_flag=opts.nac_flag, ...
                    abs_flag=opts.abs_flag);
            catch ME
                handwarning(ME)
            end
        end

        function this = create_v_moving_average(source_lm_path, opts)
            %% Args:
            % source_lm_path {mustBeFolder}
            % opts.tag {mustBeTextScalar} = "-start"
            % opts.tag0 {mustBeTextScalar} = "-start0"
            % opts.taus double = 10*ones(1,11)
            % opts.taus1 double = []
            % opts.starts double = []
            % opts.coarsening_time double = 3600 % sec; frames after this time are coarsened for throughput speed
            % opts.tracer {mustBeTextScalar} = "unknown"

            arguments
                source_lm_path {mustBeFolder}
                opts.tag {mustBeTextScalar} = "-start"
                opts.tag0 {mustBeTextScalar} = "-start0"
                opts.taus double = 10*ones(1,11)
                opts.taus1 double = []
                opts.starts double = []
                opts.coarsening_time double = 3600 % sec; frames after this time are coarsened for throughput speed
                opts.tracer {mustBeTextScalar} = "unknown"
                opts.do_jsr logical = false
                opts.do_bmc logical = true
            end

            import mlsiemens.BrainMoCo2
            tag = opts.tag;
            tag0 = opts.tag0;
            taus = opts.taus;
            taus1 = opts.taus1;
            starts = opts.starts;
            M = length(starts);
            tracer = opts.tracer;

            if isempty(taus1) && ...
                    opts.coarsening_time < sum(taus) - taus(end)/2 % use data reductions
                N1 = mlsiemens.BrainMoCo2.coarsening_index(taus, coarsening_time=opts.coarsening_time) - 1;
                taus = opts.taus(1:N1);
                taus1 = opts.taus(N1+1:end);
            end

            if BrainMoCo2.N_PROC > 1
                parfor (si = 1:M, BrainMoCo2.N_PROC)
                    try
                        obj = BrainMoCo2.create_tagged(source_lm_path, tag=tag, starts=starts(si));
                        [lmframes,skip] = BrainMoCo2.mat2lmframes(taus, start=starts(si));
                        obj.build_scan( ...
                            LMFrames=lmframes, Skip=skip, tracer=tracer, tag=tag, tag0=tag0, starts=starts(si), ...
                            do_jsr=opts.do_jsr, do_bmc=opts.do_bmc); %#ok<PFBNS>
                    catch ME
                        handwarning(ME)
                    end
                end
            else
                for si = 1:M
                    try
                        obj = BrainMoCo2.create_tagged(source_lm_path, tag=tag, starts=starts(si));
                        [lmframes,skip] = BrainMoCo2.mat2lmframes(taus, start=starts(si));
                        obj.build_scan( ...
                            LMFrames=lmframes, Skip=skip, tracer=tracer, tag=tag, tag0=tag0, starts=starts(si), ...
                            do_jsr=opts.do_jsr, do_bmc=opts.do_bmc);
                    catch ME
                        handwarning(ME)
                    end
                end
            end

            % objects made inside parfor don't survive it; callers need this.recon_params
            this = BrainMoCo2(source_lm_path=source_lm_path);
            this.recon_params = mlsiemens.BrainMoCoParams2();

            if ~isempty(taus1) % use data reductions
                try
                    this = BrainMoCo2.create_tagged(source_lm_path, tag=tag, starts=opts.coarsening_time); 
                    [lmframes,skip] = BrainMoCo2.mat2lmframes(taus1, start=opts.coarsening_time);
                    this.build_scan( ...
                        LMFrames=lmframes, Skip=skip, tracer=tracer, tag=tag, tag0=tag0, starts=opts.coarsening_time, ...
                            do_jsr=opts.do_jsr, do_bmc=opts.do_bmc);
                catch ME
                    handwarning(ME)
                end
            end
        end

        function [s,r] = cscript_bmc(data_folder, params_file)
            arguments
                data_folder {mustBeFolder}
                params_file {mustBeFile}
            end
            js = fullfile("C:", "JSRecon12", "BrainMotionCorrection", "BMC.js");
            [s,r] = mlsiemens.JSRecon12.cscript(js, [data_folder, params_file]);
        end

        function ic = cumul2frames(ic, opts)
            arguments
                ic mlfourd.ImagingContext2
                opts.taus double = [2*ones(1,30) 10*ones(1,24)] % for easy testing
            end

            S = size(ic);
            S_ = S(1:rank(ic)-1);
            M = length(opts.taus);
            L = zeros(M, M);
            for m = 1:M
                for n = m:M
                    L(m,n) = opts.taus(n);
                end
                T = sum(opts.taus(m:M));
                L(m,:) = L(m,:)/T;
            end

            ifc = ic.imagingFormat;
            mat = ifc.img;
            mat = reshape(double(mat), [prod(S_) M]); % voxels x \hat{alpha}

            B = mat'; % voxels x times -> times x voxels
            X = zeros(size(B));
            Nvoxels = size(B, 2);
            for v = 1:Nvoxels
                X(:,v) = lsqnonneg(L, B(:,v));
            end

            mat = X'; % times x voxels -> voxels x times
            ifc.img = single(reshape(mat, [S_ M]));
            ic = mlfourd.ImagingContext2(ifc);
            ic.fileprefix = strcat(ic.fileprefix, "-", stackstr(use_dashes=true));
        end

        function ic = cumul2frames4d(ic, opts)
            arguments
                ic mlfourd.ImagingContext2
                opts.taus double = [2*ones(1,30) 10*ones(1,24)]
                opts.blur double = 3.567 % fwhh
            end

            import mlsiemens.BrainMoCo2.make_mask
            S = size(ic);
            S_ = S(1:rank(ic)-1);
            M = length(opts.taus);
            L = zeros(M, M);
            for m = 1:M
                for n = m:M
                    L(m,n) = opts.taus(n);
                end
                T = sum(opts.taus(m:M));
                L(m,:) = L(m,:)/T;
            end

            vec_mask = reshape(logical(make_mask(ic)), [prod(S_), 1]);
            Nmask = sum(vec_mask);

            ic = ic.blurred(opts.blur);
            ifc = ic.imagingFormat;
            mat = reshape(double(ifc.img), [prod(S_), M]); % voxels x \hat{alpha}
            mat1 = zeros(Nmask, M);
            for m = 1:M
                mat1(:,m) = mat(vec_mask, m);
            end

            B = mat1'; % voxels x times -> times x voxels
            X = zeros(size(B));
            Nmask = size(B, 2);
            for v = 1:Nmask
                X(:,v) = lsqnonneg(L, B(:,v));
            end

            mat1 = X'; % times x voxels -> voxels x times
            for m = 1:M
                mat(vec_mask, m) = mat1(:,m); 
            end
            ifc.img = single(reshape(mat, [S_, M]));
            ifc.fileprefix = strcat(ifc.fileprefix, "-", stackstr(use_dashes=true));
            ic = mlfourd.ImagingContext2(ifc);
        end

        function deliver_products(sub, ses, opts)
            arguments
                sub {mustBeText}
                ses {mustBeText}
                opts.source_pet_path {mustBeFolder}
            end
            
            % gather recons into folder "pet"
            products_path = myfileparts(opts.source_pet_path);
            mg = [mglob(fullfile(products_path, "*.nii.gz")), ...
                  mglob(fullfile(products_path, "*.json")), ...
                  mglob(fullfile(products_path, "*.log"))];
            for mgi = 1:length(mg)
                ensuredir(fullfile(products_path, "pet"));
                movefile(mg(mgi), opts.source_pet_path);
            end

            %% copy recons to chpc

            % try
            %     s = ""; m = ""; mid = "";
            %     chpc_pet_path = strrep(opts.source_pet_path, ...
            %         "D:", fullfile("V:", "jjlee", "Singularity"));
            %     [s,m,mid] = copyfile(opts.source_pet_path, chpc_pet_path);
            % catch ME
            %     handwarning(ME)
            %     disp(s)
            %     disp(m)
            %     disp(mid)
            % end
        end
        
        function ic = deconv_moving(ic, opts)
            %% https://stats.stackexchange.com/questions/67907/extract-data-points-from-moving-average
            %  Note fabree's answer only.

            arguments
                ic mlfourd.ImagingContext2
                opts.starts double = []
                opts.taus double = 10*ones(1,29)
                opts.dt double {mustBeInteger} = 1
            end
            [starts,taus] = mlsiemens.BrainMoCo2.expand_starts(opts.starts, opts.taus, dt=opts.dt);
            fileprefix = ic.fileprefix;
            sz = size(ic);
            Nvoxels = prod(sz(1:3));
            M = length(starts);
            N = length(taus);
            P = M*N;
            assert(sz(4) == P, stackstr())
            
            L = tril(ones(P,P), M-1) - tril(ones(P,P), -1);
            L = L/M;

            ifc = ic.imagingFormat;
            img = reshape(ifc.img, [Nvoxels, P]);
            ifc.img = []; % reduce memory
            for vi = 1:Nvoxels
                img(vi,:) = single(lsqnonneg(L, img(vi,:)')');
            end
            sz1 = [sz(1:3) P];
            ifc.img = reshape(img, sz1);
            ifc.fileprefix = fileprefix+"-deconv-moving";
            timesStart = cumsum(taus) - taus;
            timesDeconv = starts' + timesStart; % M x N matrix
            timesDeconv = reshape(timesDeconv, [1, P]);
            timesDeconv = sort(timesDeconv); % not required, but defensive
            s = struct("timesDeconv", timesDeconv);
            ifc.addJsonMetadata(s);
            ifc.save();
            ic = mlfourd.ImagingContext2(ifc);
        end

        function ic = diff_cumul(ic, opts)
            arguments
                ic mlfourd.ImagingContext2
                opts.taus double = []
            end
            M = size(ic, rank(ic));

            % reshape, time-average -> cumulative time-integral, finite difference in time
            ifc = ic.imagingFormat;
            sz = size(ifc);
            sz_ = sz(1:rank(ifc)-1);
            mat = reshape(double(ifc.img), [prod(sz_) M]); % voxels x \hat{alpha}
            mat = diff(mat, 1, 2);
            if ~isempty(opts.taus)
                assert(M == length(opts.taus))
                dt_ = opts.taus(2:end); % forward finite differencing
                mat = mat./dt_; % \partial_t \int^t dt' tac(t')
            end

            % package product
            ifc.img = single(reshape(mat, [sz_ M-1]));
            ic = mlfourd.ImagingContext2(ifc);
            ic.fileprefix = strcat(ic.fileprefix, "-", stackstr(use_dashes=true));
        end        
        
        function [starts, taus] = expand_starts(starts, taus, opts)
            arguments
                starts double
                taus double
                opts.time_delay double {mustBeInteger} = 0
                opts.dt double {mustBeInteger} = 1
            end
            if isempty(starts)
                starts = 0:opts.dt:(taus(1)-1);
            end
            starts = starts + opts.time_delay;
        end
        
        function tf = has_date_and_time(ses_str)
            arguments
                ses_str string {mustBeText}
            end

            tf = false(size(ses_str));
            for tfi = 1:length(tf)
                re = regexp(ses_str(tfi), "[a-zA-Z\-_]+(?<date>\d{8})(?<time>\d+)$", "names");
                if ~isempty(re)
                    len = length(re.time{1});
                    tf(tfi) = len >= 4; % at least has yyyyMMddHHmm
                end
            end
        end

        function proto = ic_prototype(opts)
            %% prototype of zeros whose NIfTI header and json sidecar come from the e7 recon itself,
            %  via mlsiemens.E7Interfile of opts.v_fqfn and its .v.hdr and .mhdr.  Replaces the
            %  former vision_zeros_{220x220,440x440}x159.{nii.gz,json}, which carried one [15O]O2
            %  recon's metadata into every product.
            %
            %  opts.v_fqfn:  an e7 image, e.g., from find_v_prototype(); required
            %  opts.recon_params:  unused; kept for callers
            %  opts.include_frame:  describe the one frame of opts.v_fqfn; false for products
            %      assembled from many frames, whose timing is added by the caller

            arguments
                opts.v_fqfn {mustBeTextScalar} = ""
                opts.recon_params mlsiemens.IReconParams = mlsiemens.BrainMoCoParams2()
                opts.include_frame logical = false
            end
            if ~isfile(opts.v_fqfn)
                error("mlsiemens:FileNotFoundError", ...
                    "%s: requires an e7 image for its headers; received ""%s""", stackstr(), opts.v_fqfn)
            end

            e7 = mlsiemens.E7Interfile(opts.v_fqfn);
            ifc = mlfourd.ImagingFormatContext2(zeros(e7.matrix_size, "single"));
            ifc.filesuffix = ".nii.gz";
            ifc.hdr = e7.nifti_hdr(ifc.hdr);
            j = e7.json_metadata( ...
                include_frame=opts.include_frame, legacy_flip=mlsiemens.BrainMoCo2.legacy_flip());
            [images_path, ~] = fileparts(opts.v_fqfn);
            [ses_path, images_folder] = fileparts(images_path);
            lm_folder = regexprep(string(images_folder), "-(DynamicBMC|StaticBMC)$", "");
            j.umap_source = mlsiemens.BrainMoCo2.umap_source(ses_path, lm_folder=lm_folder);
            j.attenuation = mlsiemens.BrainMoCo2.attenuation_record(ses_path, lm_folder);
            j.code_provenance = mlsiemens.BrainMoCo2.code_provenance();
            ifc.json_metadata = j;
            proto = mlfourd.ImagingContext2(ifc);
        end

        function s = relative_ct_time(s, ses_path)
            %% adds AcquisitionTimeRelativeToListmodeStart (s; negative = CT before PET): the CT's
            %  DICOM AcquisitionDate/Time (scanner local time) minus the listmode start encoded in
            %  ses-<yyyyMMddHHmmss> (same local clock, 1-s resolution).  The e7 "GMT" is not used:
            %  the console offsets it 6 h without DST.  NaN with a note if either time is missing.
            ses = regexp(string(ses_path), "ses-(?<dt>\d{14})", "names", "once");
            s.AcquisitionTimeNote = "AcquisitionDate/Time: DICOM, scanner local time; " + ...
                "AcquisitionTimeRelativeToListmodeStart: seconds from ses-<yyyyMMddHHmmss> (1-s resolution)";
            s.AcquisitionTimeRelativeToListmodeStart = NaN;
            if isempty(ses) || ~isfield(s, "AcquisitionDate") || ~isfield(s, "AcquisitionTime")
                return
            end
            tok = regexp(string(s.AcquisitionTime), "^(\d{2})(\d{2})(\d{2}(?:\.\d+)?)", "tokens", "once");
            if isempty(tok)
                return
            end
            ct = datetime(string(s.AcquisitionDate), InputFormat="yyyyMMdd") + ...
                hours(str2double(tok(1))) + minutes(str2double(tok(2))) + seconds(str2double(tok(3)));
            lm = datetime(ses.dt, InputFormat="yyyyMMddHHmmss");
            s.AcquisitionTimeRelativeToListmodeStart = seconds(ct - lm);
        end

        function s = code_provenance()
            %% the mlsiemens checkout that built a product:  commit SHA, whether tracked files were
            %  modified, and its path; state "unmeasured" with a reason if git cannot say.
            root = fileparts(fileparts(fileparts(mfilename("fullpath"))));  % src/+mlsiemens/ -> repo
            s = struct("state", "unmeasured", "mlsiemens_path", string(root));
            [st, sha] = system(sprintf('git -C "%s" rev-parse HEAD', root));
            sha = strtrim(string(sha));
            if st ~= 0 || isempty(regexp(sha, "^[0-9a-f]{40}$", "once"))
                s.reason = "git rev-parse failed: " + sha;
                return
            end
            [st2, dirty] = system(sprintf('git -C "%s" status --porcelain --untracked-files=no', root));
            s.state = "measured";
            s.mlsiemens_commit = sha;
            s.mlsiemens_modified = st2 == 0 && strlength(strtrim(string(dirty))) > 0;
        end

        function s = attenuation_record(ses_path, lm_folder)
            %% what the run in ses_path/<lm_folder> used for attenuation, for the json sidecar.
            %  e7 leaves "method of attenuation correction" empty for BMC images and does not list
            %  attenuation among the applied corrections, so the record is taken from the mu-maps
            %  that e7_ct2umap wrote in <lm_folder>-BMC-Converted, and from the batch files that
            %  passed them to the reconstruction.  state "unmeasured" with the reason if they are
            %  gone, never an empty pass.
            %
            %  MuMap, MuMapBedRemoved:  the two mu-maps, with the patient bed and without
            %  MuMax:  1/cm
            %  AttenuatingVolume_mL, AttenuatingVolumeBedRemoved_mL:  volume with mu > MuThreshold
            %  BedVolume_mL:  their difference;  BedInView:  BedVolume_mL > BedVolumeThreshold_mL.
            %      A CT whose field of view crops the bed, e.g., the 300-mm brain CT rather than
            %      the 500-mm AC CT, leaves the bed out of the attenuation correction.
            %  MuMapPassedToRecon:  a batch file of the run passes the mu-map with -u

            arguments
                ses_path {mustBeTextScalar}
                lm_folder {mustBeTextScalar}
            end
            conv = fullfile(ses_path, string(lm_folder) + "-BMC-Converted");
            s = struct("state", "unmeasured", "reason", "no mu-map under " + string(conv));
            try
                d = dir(fullfile(conv, "**", "*-umap_000_000.v"));
                if isempty(d)
                    return
                end
                umap = string(fullfile(d(1).folder, d(1).name));
                nobed = strrep(umap, "-umap_000_000.v", "-umapBedRemoval_000_000.v");
                threshold = 0.02;  % 1/cm; water is 0.096
                bed_threshold_mL = 50;
                [vol, mumax, e7] = volume_above(umap);
                s = struct("state", "measured");
                s.MuMap = umap;
                s.MuMapMatrixSize = e7.matrix_size;
                s.MuMapVoxelSize = e7.mmppix;
                s.MuMapFieldOfView_mm = e7.matrix_size(1) * e7.mmppix(1);
                s.MuMax = mumax;
                s.MuThreshold = threshold;
                s.AttenuatingVolume_mL = vol;
                if isfile(nobed)
                    s.MuMapBedRemoved = nobed;
                    s.AttenuatingVolumeBedRemoved_mL = volume_above(nobed);
                    s.BedVolume_mL = vol - s.AttenuatingVolumeBedRemoved_mL;
                    s.BedVolumeThreshold_mL = bed_threshold_mL;
                    s.BedInView = s.BedVolume_mL > bed_threshold_mL;
                else
                    s.BedInView = "unmeasured: no bed-removed mu-map";
                end
                passed = false;
                [~, umap_name] = fileparts(strrep(umap, "_000_000.v", ".mhdr"));
                for b = asrow(dir(fullfile(conv, "**", "*.bat")))
                    txt = fileread(fullfile(b.folder, b.name));
                    if contains(txt, "-u ") && contains(txt, umap_name)
                        passed = true;
                        break
                    end
                end
                s.MuMapPassedToRecon = passed;
                s.Note = "e7 does not record attenuation correction in the image header of BMC " + ...
                    "reconstructions; this record is measured from the run's mu-maps and batch files";
            catch ME
                s = struct("state", "unmeasured", "reason", string(ME.identifier) + ": " + string(ME.message));
            end

            function [vol, mumax, e7] = volume_above(fqfn)
                e7 = mlsiemens.E7Interfile(fqfn);
                fid = fopen(fqfn, "r", "ieee-le");
                mu = fread(fid, Inf, "single=>single");
                fclose(fid);
                mumax = double(max(mu));
                vol = double(sum(mu > threshold)) * prod(e7.mmppix) / 1000;
            end
        end

        function s = umap_source(ses_path, opts)
            %% the CT series whose DICOMs BMC turned into the mu-map:  ses_path/lm/CT, else the first
            %  ses_path/lm-*/CT.  state "measured" with SeriesNumber, SeriesDescription,
            %  ReconstructionDiameter (FOV, mm), ConvolutionKernel, AcquisitionTime, TableHeight;
            %  else state "unmeasured" with the reason, never an empty pass.  Distinguishes the
            %  500-mm "AC CT" from the 300-mm display CT, which crops the couch (SPEC-TRACE-108293).

            %  opts.lm_folder:  the working listmode folder of the run, e.g., "lm-co2-start0"; its CT
            %      is preferred, so that sessions with several listmode folders report their own.

            arguments
                ses_path {mustBeTextScalar}
                opts.lm_folder {mustBeTextScalar} = ""
            end
            s = struct("state", "unmeasured", "reason", "no lm/CT or lm-*/CT under " + string(ses_path));
            cands = [string(fullfile(ses_path, "lm", "CT")), asrow(mglob(fullfile(ses_path, "lm-*", "CT")))];
            if ~isemptytext(opts.lm_folder)
                cands = [string(fullfile(ses_path, opts.lm_folder, "CT")), cands];
            end
            for c = asrow(cands)
                if ~isfolder(c)
                    continue
                end
                d = dir(fullfile(c, "*.dcm"));
                if isempty(d)
                    d = dir(c);
                    d = d(~[d.isdir]);
                end
                if isempty(d)
                    s.reason = "no files in " + c;
                    continue
                end
                try
                    info = dicominfo(fullfile(d(1).folder, d(1).name));
                    fields = ["SeriesNumber", "SeriesDescription", "ReconstructionDiameter", ...
                        "ConvolutionKernel", "AcquisitionDate", "AcquisitionTime", "TableHeight"];
                    s = struct("state", "measured", "path", c);
                    for f = fields
                        if isfield(info, f)
                            s.(f) = info.(f);
                        end
                    end
                    s = mlsiemens.BrainMoCo2.relative_ct_time(s, ses_path);
                    return
                catch ME
                    s.reason = "dicominfo failed on " + c + ": " + ME.message;
                end
            end
        end

        function v_fqfn = find_v_prototype(ses_path, opts)
            %% first e7 image in ses_path/<lm_prefix><tag>*<folder_tag>/, for ic_prototype()

            arguments
                ses_path {mustBeTextScalar}
                opts.lm_prefix {mustBeTextScalar} = "lm"
                opts.tag {mustBeTextScalar} = "-start"
                opts.folder_tag {mustBeTextScalar} = "-DynamicBMC"
            end
            g = mglob(fullfile(ses_path, opts.lm_prefix + opts.tag + "*" + opts.folder_tag, "*_000_000.v"));
            if isempty(g)
                error("mlsiemens:FileNotFoundError", "%s: no e7 image in %s", stackstr(), ...
                    fullfile(ses_path, opts.lm_prefix + opts.tag + "*" + opts.folder_tag))
            end
            v_fqfn = g(1);
        end

        function state = bmc_js_state(fqfn)
            %% "patched" | "unpatched" | "unrecognized" | "absent" for Siemens' BMC.js.
            %  Its "Collecting results -> Dynamic BMC" loop runs, for each frame ii,
            %      fso.CopyFile( BMCInput + "-LM-00-dynamic_mc" + "*", OutDYN + "\\" );
            %  whose wildcard copies all frames, so NFrames iterations write NFrames^2 frames.
            %  "patched":  that CopyFile is followed by break;  (MATTA, 2026-10-31; SHA-256
            %      6a5e0af74370162791ad7c260ff327ff6312d9ba37527586ec4f26f96d9c21d4)
            %  "unpatched":  that CopyFile is present without break;  (Siemens original SHA-256
            %      baafb92b4cc66b3bf943467244cb4c8a996c3c23c643a55613ef1001f567ba2d)
            %  "unrecognized":  no such CopyFile, e.g., a different BMC.js version; not judged
            %  Judged by code, not hash, so comments or line endings don't matter.

            arguments
                fqfn {mustBeTextScalar}
            end
            if ~isfile(fqfn)
                state = "absent";
                return
            end
            lines = strip(readlines(fqfn));
            idx = find(contains(lines, "CopyFile") & contains(lines, "dynamic_mc"" + ""*"""), 1);
            if isempty(idx)
                state = "unrecognized";
                return
            end
            following = lines(idx+1:end);
            following = following(strlength(following) > 0 & ~startsWith(following, "//"));
            if ~isempty(following) && startsWith(following(1), "break;")
                state = "patched";
            else
                state = "unpatched";
            end
        end

        function ic = interp1_missing(ic, opts)
            arguments
                ic mlfourd.ImagingContext2
                opts.dt double = 2
            end

            fileprefix = ic.fileprefix;
            timesMid = asrow(ic.json_metadata.timesMid); % expected to have nans
            valid = ~isnan(timesMid);
            if length(valid) == length(timesMid) % no interp1 needed
                return
            end
            timesValid = timesMid(valid);
            t = timesMid(1):opts.dt:timesMid(end);

            ifc = ic.imagingFormat;
            ifc.img(:,:,:,~valid) = [];
            ic = mlfourd.ImagingContext2(ifc);
            ic = ic.interp1(timesValid, t);
            ic.addJsonMetadata(struct("timesMid", t));
            ic.fileprefix = fileprefix + "-interp1";
        end

        function ic = make_mask(ic, opts)
            %% using first frame of 4D data, then blurring, threshing, binarizing,
            %  and removing inferior Nscatter frames corrupted by scattering.

            arguments
                ic mlfourd.ImagingContext2
                opts.blur double = 10
                opts.thresh double = 1000
                opts.Nscatter double = 5
            end
            fp = ic.fileprefix;
            
            if rank(ic) < 3
                ic = ones(ic);
                return
            end
            if rank(ic) == 4
                % reduce to 3D
                ifc = ic.nifti;
                ifc.img = ifc.img(:,:,:,1);
                ic = mlfourd.ImagingContext2(ifc);
            end
            ic = ic.blurred(opts.blur);
            ic = ic.thresh(opts.thresh);
            ic = ic.binarized();
            ifc = ic.nifti;
            ifc.img(:,:,1:opts.Nscatter) = 0; % remove scattering below neck
            ic = mlfourd.ImagingContext2(ifc);
            ic.fileprefix = fp + "_" + stackstr();
        end

        function [lmf,sk] = mat2lmframes(taus, opts)
            arguments
                taus {mustBeInteger} = 60
                opts.start {mustBeInteger} = 0
                opts.use_skip = mlsiemens.BrainMoCo2.USE_SKIP
            end
            frame_durations = mat2str(asrow(taus));
            frame_durations = strrep(frame_durations, ' ', ',');
            if strcmp(frame_durations(1), '[')
                frame_durations = frame_durations(2:end);
            end
            if strcmp(frame_durations(end), ']')
                frame_durations = frame_durations(1:end-1);
            end
            if opts.use_skip                
                lmf = num2str(opts.start)+":"+frame_durations;
                sk = opts.start;
                return
            end
            lmf = num2str(opts.start)+":"+frame_durations;
            sk = 0;
        end

        function s = sread(filename, shape)
            %% sinograms
            %  Args:
            %     filename {mustBeFile}
            %     shape double = [520 50 815 33]

            arguments
                filename {mustBeFile}
                shape double = [520 50 815 33]
            end

            fid = fopen(filename, "r", "ieee-le");
            s = fread(fid, Inf, "single");
            s = single(s);
            s(s < 0) = 0;
            s = reshape(s, shape);
            s = flip(flip(s, 1), 2);
            fclose(fid);
        end

        function [st,T] = taus2starts(taus)
            arguments
                taus double = [2*ones(1,30) 10*ones(1,24)]
            end
            cumsums = cumsum(taus);
            st = [0 cumsums(1:end-1)];
            T = cumsums(end);
        end

        function ic = v2ic(varargin)
            %% Args follow vread.
            proto = mlsiemens.BrainMoCo2.ic_prototype(v_fqfn=varargin{1}, include_frame=true);
            ifc = proto.imagingFormat;
            ifc.img = mlsiemens.BrainMoCo2.vread(varargin{:});
            ifc.fileprefix = mybasename(varargin{1});
            ifc.filepath = fullfile(pwd, myfileparts(varargin{1}));
            ic = mlfourd.ImagingContext2(ifc);
        end

        function v = vread(filename, opts)
            %% reads an e7 image, oriented for a NIfTI whose header is E7Interfile.nifti_hdr():
            %  voxel indices increase toward patient Left, Anterior, Superior.  e7 writes arrays
            %  in gantry-fixed axes, so the flips depend on head-first or feet-first; see
            %  mlsiemens.E7Interfile.flips().  Head-first and feet-first images then agree.
            %  Args:
            %     filename {mustBeFile}
            %     opts.recon_params mlsiemens.IReconParams:  gives the shape if filename has no
            %         Interfile header (filename + ".hdr"); the header's matrix size is preferred
            %     opts.legacy_flip logical = BrainMoCo2.legacy_flip():  flip x and y whatever the
            %         patient position, as through 2026-12; this leaves head-first images rotated
            %         180 degrees about the anterior-posterior axis.  For reproducing older products.

            arguments
                filename {mustBeFile}
                opts.recon_params mlsiemens.IReconParams = mlsiemens.BrainMoCoParams2()
                opts.legacy_flip logical = mlsiemens.BrainMoCo2.legacy_flip()
            end

            shape_ = shape(opts.recon_params);
            flips = [true true false];  % legacy; also used when there is no header to consult
            if isfile(string(filename) + ".hdr")
                e7 = mlsiemens.E7Interfile(filename);
                shape_ = e7.matrix_size;
                flips = e7.flips(legacy=opts.legacy_flip);
            end

            fid = fopen(filename, "r", "ieee-le");
            v = fread(fid, Inf, "single");
            fclose(fid);
            v = single(v);
            v(v < 0) = 0;
            v = reshape(v, shape_);
            for d = find(flips)
                v = flip(v, d);
            end
        end

        function tf = legacy_flip(tf)
            %% switch for the orientation of NIfTI products made from e7 images.
            %      BrainMoCo2.legacy_flip()       returns the switch; false unless set
            %      BrainMoCo2.legacy_flip(true)   products as through 2026-12:  x and y flipped
            %          whatever the patient position, so that head-first scans are rotated 180
            %          degrees about the anterior-posterior axis relative to feet-first scans
            %      BrainMoCo2.legacy_flip(false)  head-first and feet-first products agree, and
            %          agree with their NIfTI headers (default)
            %  The switch is the environment variable MLSIEMENS_LEGACY_FLIP ("1" for true), so
            %  that it may also be set before MATLAB starts; set it before opening a parallel
            %  pool.  Every sidecar records which was used, in NiftiOrientation.

            if nargin > 0
                setenv("MLSIEMENS_LEGACY_FLIP", string(double(logical(tf))));
            end
            tf = strcmp(strtrim(getenv("MLSIEMENS_LEGACY_FLIP")), "1");
        end

        function img = zeros(recon_params, opts)
            arguments
                recon_params mlsiemens.IReconParams = mlsiemens.BrainMoCoParams2()
                opts.dim4 {mustBeNumeric} = []
            end
            if isempty(opts.dim4)
                img = zeros(shape(recon_params), 'single');
            else
                shape_ = [shape(recon_params) opts.dim4];
                img = zeros(shape_, 'single');
            end
        end

        function ifc = match_lm_to_dcm(lm, dcm, opts)
            arguments
                lm
                dcm
                opts.fileprefix {mustBeText} = "";
            end

            ifc_lm = mlfourd.ImagingFormatContext2(lm);            
            ifc_dcm = mlfourd.ImagingFormatContext2(dcm);

            % Products made with BrainMoCo2.legacy_flip(true), or before 2026-12-27, are rotated
            % 180 degrees about the anterior-posterior axis if the scan was head-first; undo that.
            % Products whose sidecar says PatientConsistent already agree with DICOM.
            j = ifc_lm.json_metadata;
            consistent = isstruct(j) && isfield(j, "NiftiOrientation") && ...
                isfield(j.NiftiOrientation, "PatientConsistent") && ...
                isequal(j.NiftiOrientation.PatientConsistent, true);
            if ~consistent
                ifc_lm.img = flip(flip(ifc_lm.img, 1), 3);
            end
            
            % start with dcm as prototype
            ifc = copy(ifc_dcm);
            ifc.img = ifc_lm.img;  % update img with lm
            ifc.hdr.dime = ifc_lm.hdr.dime;  % update dime with lm

            % update srow_z with lm
            srow_z_dcm = ifc_dcm.hdr.hist.srow_z;
            srow_z_dcm(3) = ifc_lm.hdr.hist.srow_z(3);
            ifc.hdr.hist.srow_z = srow_z_dcm;

            % save
            ifc.json_metadata = ifc_lm.json_metadata;
            if isemptytext(opts.fileprefix)
                ifc.fileprefix = ifc_lm.fileprefix + "_matched2dcm";
            else
                ifc.fileprefix = opts.fileprefix;
            end
            ifc.save
        end
    end

    %% PROTECTED

    properties (Access = protected)
        source_lm_path_
    end
    
    %  Created with mlsystem.Newcl, inspired by Frank Gonzalez-Morphy's newfcn.
end
