classdef Test_JSReconBuilder_Win < matlab.unittest.TestCase
    %% Demonstrates rawdata management with BrainMoCoBuilder, reconstructions with BrainMoCo2.
    %  
    %  Created 04-Sep-2023 11:58:00 by jjlee in repository /Users/jjlee/MATLAB-Drive/mlsiemens/test/+mlsiemens_unittest.
    %  Developed on Matlab 9.14.0.2337262 (R2023a) Update 5 for MACI64.  Copyright 2023 John J. Lee.
    
    properties
        testObj
        bar_alpha_smaller_fqfn
    end
    
    methods (Test)
        function test_afun(this)
            import mlsiemens.*
            this.assumeEqual(1,1);
            this.verifyEqual(1,1);
            this.assertEqual(1,1);
        end
        
        %% examples of using BrainMoCoBuilder to manage LM and DICOM

        function test_construct_bmcbuilder(this)
            cd("/home/usr/jjlee/mnt/CHPC_scratch/Singularity/CCIR_01211");
            ld = load('info_20250905234200.mat');
            info13 = ld.info(end-12:end, :);
            
            mlsiemens.BrainMoCoBuilder.construct_bmcbuilder(info13.subs_pet', info13)
        end

        function test_construct_bmcbuilder_more_t1w(this)
            cd("/home/usr/jjlee/mnt/CHPC_scratch/Singularity/CCIR_01211");
            ld = load('info_20250905234200.mat');
            info = [ld.info(ascol([60,67,69,72:74,77:82]), :)];  % 31
            
            mlsiemens.BrainMoCoBuilder.construct_bmcbuilder_more_t1w(info.subs_pet', info)
        end

        function test_BMCBuilder_build_all_phantoms(this)

            % specify subjects and their info
            sub_nums = mlsiemens.SiteConfig.ids("subs_phantoms")';
            sub_nums = sort(sub_nums);
            PET_ID_0 = { ...
                'FDG_Phantom_20260202'; ...
                'PIB_Phantom_02122026'; ...
                '015_water_phantom_20160226'; ...
                'FDG_tap_water_phantom_20260302'; ...
                'O15_water_phantom2_20260323'};
            PET_ID_1 = { ...
                'FDG_Phantom_1_FDG_Phantom_20260202'; ...
                'PIB_Phantom_02122026_PIB_Phantom_02122026'; ...
                'Phantom3_015_water_phantom_20160226'; ...
                'FDGphantom+tap_water_FDGphantom+tap_water'; ...
                'Phantom5_O15_water_phantom2_20260323'};
            MRI_ID = {''; ''; ''; ''; ''};
            T1_PATH = {''; ''; ''; ''; ''};
            PARCEL_PATH = {''; ''; ''; ''; ''};
            T = table(sub_nums, PET_ID_0, PET_ID_1, MRI_ID, T1_PATH, PARCEL_PATH);
            T = sortrows(T, "sub_nums");

            % prefer working in vglab2:/vgpool02/data2/jjlee/bmcbuilder
            visionlmdir = "/vgpool02/data2/listmode/phantoms";
            petdcmdir = "/data/nil-bluearc/vlassenko/RAW_IMAGES/PET/phantoms";
            mridcmdir = "/data/nil-bluearc/vlassenko/RAW_IMAGES/MRI/phantoms";
            workdir = "/vgpool02/data2/jjlee/bmcbuilder";
            ensuredir(workdir);
            cd(workdir)

            for sidx = 2:2 % 1:length(sub_nums)
                
                % init identifiers
                sub_num = sub_nums(sidx);
                sub = "sub-" + sub_num;
                pet_id_0 = PET_ID_0(sidx);                
                pet_id_1 = PET_ID_1(sidx);                
                bmcblmdir = fullfile(workdir, sub, "lm");
                bmcbdcmdir = fullfile(workdir, sub, "dcm");

                % populate lm/
                ensuredir(bmcblmdir);
                pwd0 = pushd(bmcblmdir);
                listmode_folders = mglob(fullfile(visionlmdir, pet_id_1));
                for lmf = listmode_folders
                    listmode_fold = sub_num + "_" + mybasename(lmf);
                    if ~isfolder(mybasename(lmf))
                        mysystem(sprintf("ln -s %s %s", lmf, listmode_fold));
                    end
                end
                popd(pwd0);

                % populate dcm/pet/
                ensuredir(fullfile(bmcbdcmdir, "pet"))
                pwd0 = pushd(fullfile(bmcbdcmdir, "pet"));
                pet_folders = mglob(fullfile(petdcmdir, pet_id_0));
                pet_folders = pet_folders(~endsWith(pet_folders, ".zip"));
                for pf = pet_folders
                    raw_images_fold = sub_num + "_" + mybasename(pf);
                    if ~isfolder(raw_images_fold)
                        mysystem(sprintf("ln -s %s %s", pf, raw_images_fold));
                    end
                end
                popd(pwd0);

                bmcb = mlsiemens.BrainMoCoBuilder(raw_lm_path=bmcblmdir);  % assumes swappable ["lm/", "dcm/"]
                bmcb.build_rawdata(do_pet=true, do_mri=false);
            end
        end

        function test_BMCBuilder_build_crosscal_manifest(this)
            %% stages "ready" phantoms of the site configuration's crosscal_phantoms.csv on vglab2; set env SUBS
            %  (space-separated) to restrict.  Each staged session gets lm/{listmode, norm, CT}.
            %  Run via bin/vglab2_matlab_batch.sh; then MATTA pulls with scp -O -r -p.

            this.assumeTrue(isfolder("/vgpool02/data2/listmode/vision"), "requires vglab2")
            setenv("SINGULARITY_HOME", "/vgpool02/data2/jjlee/stage")
            % TestClassSetup forces PROJECT_FOLDER=CCIR_01211; a separate staging tree (e.g., the
            % AC-CT test) must be requested with CROSSCAL_PROJECT_FOLDER, applied here, after it.
            if ~isemptytext(getenv("CROSSCAL_PROJECT_FOLDER"))
                setenv("PROJECT_FOLDER", getenv("CROSSCAL_PROJECT_FOLDER"))
            end
            expected_root = fullfile(getenv("SINGULARITY_HOME"), getenv("PROJECT_FOLDER"), "sourcedata");
            subs = string.empty;
            if ~isemptytext(getenv("SUBS"))
                subs = split(string(getenv("SUBS")))';
            end
            sopts = {"subs", subs, "relink", strcmpi(getenv("CROSSCAL_RELINK"), "true")};
            if ~isemptytext(getenv("CROSSCAL_WORKDIR"))  % e.g., an AC-CT test kept apart
                sopts = [sopts, {"workdir", getenv("CROSSCAL_WORKDIR")}];
            end
            report = mlsiemens.BrainMoCoBuilder.stage_crosscal_phantoms(sopts{:});

            this.verifyEmpty(report.sub(report.outcome == "failed"), join(report.detail, newline))
            staged = report(report.outcome == "staged", :);
            this.verifyNotEmpty(staged)
            this.verifyTrue(all(startsWith(staged.detail, expected_root)), ...
                "staged outside " + expected_root + ": " + join(staged.detail, ", "))
            for si = 1:height(staged)
                lm = fullfile(staged.detail(si), "lm");
                this.verifyNumElements(mglob(fullfile(lm, "*LISTMODE*.ptd")), 1, lm)
                this.verifyNumElements(mglob(fullfile(lm, "*CALIBRATION*.ptd")), 1, lm)
                this.verifyTrue(isfolder(fullfile(lm, "CT")), lm)
            end
        end

        function test_BMCBuilder_build_crosscal(this)
            %% stages sub-<sub>'s cross-calibration bottle phantom ([18F]FDG in tap water, 5 min),
            %  the last listmode of its day, into sourcedata/sub-<sub>/ses-<yyyyMMddHHmmss>
            %  without restaging or overwriting the subject's own sessions of that day.
            %  Run on vglab2; then rsync -aL the session to the e7 box.
            %
            %  ses-<yyyyMMddHHmmss> is the listmode's own start, as for every BMC session; the vendor
            %  static recon (series 18) starts 5 min later.
            %
            %  CT:  this study holds two CT pairs, each AC (H30f) + H.U. (J30f):
            %      series 2, 3,   before the subject's CO/OO/HO/FDG scans
            %      series 15, 16, about 1 min before the phantom listmode
            %  so the phantom's CT in H.U. is series 16.

            setenv("SINGULARITY_HOME", "/vgpool02/data2/jjlee/stage")  % CHPC retired; cf. bmcbuilder/stage_sourcedata_vglab2.m
            sub_num = mlsiemens.SiteConfig.id("sub_29");
            ses = "ses-" + mlsiemens.SiteConfig.id("ses_10");
            ct_series = 16;

            bmcb = mlsiemens.BrainMoCoBuilder.construct_bmcbuilder_phantom( ...
                sub_num, ...
                lm_folder=mlsiemens.SiteConfig.id("lm_folder_01"), ...
                dcm_folder=fullfile(sub_num, mlsiemens.SiteConfig.id("dcm_session_01")), ...
                lm_pattern=mlsiemens.SiteConfig.id("lm_file_01"), ...
                ct_series=ct_series, ...
                series_pet=["15", "16", "17", "18"]);

            % exactly the phantom's listmode, with the phantom's CT
            ld = load(fullfile(bmcb.raw_lm_path, "map.mat"));
            this.verifyEqual(double(ld.map.Count), 1)
            s = ld.map.values;
            s = s{1};
            this.verifyEqual("ses-" + string(s.datetimestr), ses)
            this.verifyTrue(contains(s.ct, fullfile("DICOMS", string(ct_series), "DICOM")), s.ct)

            % sourcedata holds the phantom session, staged for e7
            ses_path = fullfile(bmcb.sourcedata, "sub-" + sub_num, ses);
            this.verifyTrue(isfolder(fullfile(ses_path, "lm", "CT")))
            this.verifyNumElements(mglob(fullfile(ses_path, "lm", "*LISTMODE*.ptd")), 1)
            this.verifyNumElements(mglob(fullfile(ses_path, "lm", "*CALIBRATION*.ptd")), 1)
            this.verifyNotEmpty(mglob(fullfile(ses_path, "pet", "*-" + ct_series + ".nii.gz")))
            this.verifyNotEmpty(mglob(fullfile(ses_path, "pet", "*FDG_Static-18.nii.gz")))

            % and nothing under the date-only session shared with the subject's scans
            this.verifyFalse(isfolder(fullfile(bmcb.sourcedata, "sub-" + sub_num, "ses-" + mlsiemens.SiteConfig.id("ses_03"))))
        end

        function test_build_grid_search_of_phantom(this)
            setenv("PROJECT_FOLDER", "CCIR_01211")

            path = fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_46"), "ses-" + mlsiemens.SiteConfig.id("ses_63"), "lm");
            tracer = "pib";
            taus = [4 8 16 32 64 128 256 512 768 17];  % 1805 sec available
            tic
            mlsiemens.BrainMoCo2.create_simple_grid_search( ...
                path, tracer=tracer, starts=0, taus=taus, expand_starts=false);
            toc
            % Elapsed time is ____ seconds.
        end

        function test_BMCBuilder_build_all_jeremydti(this)

            % specify subjects and their info
            sub_nums = mlsiemens.SiteConfig.ids("subs_jeremydti");
            sub_nums = sort(sub_nums);
            ld = load("~/mnt/CHPC_scratch/Singularity/CCIR_01211/JeremyDTI+Schaeffer_info.mat");
            T_ori = ld.jeremy_dti_schaeffer_info;
            PET_ID = cellstr(mlsiemens.SiteConfig.ids("pet_ids_01")');
            MRI_ID = cellstr(mlsiemens.SiteConfig.ids("mri_ids_01")');
            T1_PATH = cellfun(@(m) ['/data/nil-bluearc/vlassenko/Pipeline/Projects/MRI/Reprocess/' m ...
                '/Anatomical/Volume/T1/' m '_T1.nii.gz'], MRI_ID, UniformOutput=false);
            PARCEL_PATH = { ...
                ''; ...
                ''};
            T_adhoc = table(PET_ID, MRI_ID, T1_PATH, PARCEL_PATH);
            T_ori = [T_adhoc; T_ori];
            T = T_ori(contains(T_ori.PET_ID, sub_nums), :);  % select sub_nums
            T = sortrows(T, "PET_ID");

            % prefer working in vglab2:/vgpool02/data2/jjlee/bmcbuilder
            visionlmdir = "/vgpool02/data2/listmode/vision";
            petdcmdir = "/data/nil-bluearc/vlassenko/RAW_IMAGES/PET";
            mridcmdir = "/data/nil-bluearc/vlassenko/RAW_IMAGES/MRI";
            workdir = "/vgpool02/data2/jjlee/bmcbuilder";
            ensuredir(workdir);
            cd(workdir)

            for sidx = 1:length(sub_nums)
                
                % init identifiers
                sub_num = sub_nums(sidx);
                sub = "sub-" + sub_num;
                bmcblmdir = fullfile(workdir, sub, "lm");
                bmcbdcmdir = fullfile(workdir, sub, "dcm");

                % populate lm/
                ensuredir(bmcblmdir);
                pwd0 = pushd(bmcblmdir);
                listmode_folders = mglob(fullfile(visionlmdir, sub_num + "*"));
                for lmf = listmode_folders
                    if ~isfolder(mybasename(lmf))
                        mysystem(sprintf("ln -s %s", lmf));
                    end
                end
                popd(pwd0);

                % populate dcm/pet/
                ensuredir(fullfile(bmcbdcmdir, "pet"))
                pwd0 = pushd(fullfile(bmcbdcmdir, "pet"));
                fold = extractAfter(T.PET_ID{sidx}, "_");
                pet_folders = mglob(fullfile(petdcmdir, sub_num, fold + "*"));
                pet_folders = pet_folders(~endsWith(pet_folders, ".zip"));
                for pf = pet_folders
                    raw_images_fold = sub_num + "_" + mybasename(pf);
                    if ~isfolder(raw_images_fold)
                        mysystem(sprintf("ln -s %s %s", pf, raw_images_fold));
                    end
                end
                popd(pwd0);

                % populate dcm/mri/
                ensuredir(fullfile(bmcbdcmdir, "mri"))
                pwd0 = pushd(fullfile(bmcbdcmdir, "mri"));
                fold = extractAfter(T.MRI_ID{sidx}, "_");
                mri_folders = mglob(fullfile(mridcmdir, sub_num, fold + "*"));
                mri_folders = mri_folders(~endsWith(mri_folders, ".zip"));
                for mf = mri_folders
                    raw_images_fold = sub_num + "_" + mybasename(mf);
                    if ~isfolder(raw_images_fold)
                        mysystem(sprintf("ln -s %s %s", mf, raw_images_fold));
                    end
                end
                popd(pwd0);

                bmcb = mlsiemens.BrainMoCoBuilder(raw_lm_path=bmcblmdir);  % assumes swappable ["lm/", "dcm/"]
                bmcb.build_rawdata();
            end
        end

        %% examples of using BrainMoco2 to reconstruct

        function test_BMC_build_eva109(this)

            setenv("PROJECT_FOLDER", "CCIR_01483")

            path = fullfile("D:", "CCIR_01483", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_50"), "ses-" + mlsiemens.SiteConfig.id("ses_60"), "lm");
            tracer = "fdg";
            taus = [15*ones(1,4) 30*ones(1,8) 60*ones(1,5) 120*ones(1,55)];
            tic
            mlsiemens.BrainMoCo2.create_simple( ...
                path, tracer=tracer, starts = 0, taus=taus, expand_starts=false);
            toc
            % Elapsed time is ~64 min.
        end
        function test_BMC_build_laforest(this)

            setenv("PROJECT_FOLDER", "Laforest")

            path = fullfile("D:", "Laforest", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_01"), "ses-" + mlsiemens.SiteConfig.id("ses_31"), "lm");
            tracer = "fdg";
            taus = [3*ones(1,23) 5*ones(1,6) 10*ones(1,8) 30*ones(1,4) 300*ones(1,11)];
            tic
            mlsiemens.BrainMoCo2.create_simple( ...
                path, tracer=tracer, starts = 0, taus=taus, expand_starts=false);
            toc
            % Elapsed time is 4629.934149 seconds.
        end
        function test_BMC_build_vatdys(this)

            setenv("PROJECT_FOLDER", "VATDYS")

            path = fullfile("D:", "VATDYS", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_02"), "ses-" + mlsiemens.SiteConfig.id("ses_56"), "lm");
            tracer = "fdg";
            taus = [3*ones(1,23) 5*ones(1,6) 10*ones(1,8) 30*ones(1,4) 300*ones(1,11)];
            tic
            mlsiemens.BrainMoCo2.create_simple( ...
                path, tracer=tracer, starts = 0, taus=taus, expand_starts=false);
            toc
            % Elapsed time is 4629.934149 seconds.
        end
        function test_BMC_build_co(this)

            setenv("PROJECT_FOLDER", "CCIR_01211")

            path = fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_43"), "ses-" + mlsiemens.SiteConfig.id("ses_62"), "lm");
            tracer = "co";
            taus = [3*ones(1,20) 5*ones(1,48)];
            tic
            mlsiemens.BrainMoCo2.create_simple( ...
                path, tracer=tracer, starts=0, taus=taus, expand_starts=false);
            toc
            % Elapsed time is ___ seconds.
        end
        function test_BMC_create_iteration_series_co(this)
            %% Iteration series on one human [15O]CO scan:  4, 8, 16 iterations, PSF on and off.
            %  Set ITERSERIES_LM_PATH to the scan's listmode folder, e.g.,
            %  D:\CCIR_01211\sourcedata\sub-<sub>\ses-<yyyyMMddHHmmss>\lm-co, before running:
            %      setenv("ITERSERIES_LM_PATH", "...")
            %      runtests("mlsiemens_unittest.Test_JSReconBuilder_Win", ...
            %          ProcedureName="test_BMC_create_iteration_series_co")
            %  Optional ITERSERIES_ITERS, e.g., "4 8 16 32".  Optional ITERSERIES_N_PROC, the
            %  number of e7 recons run at once, each on a pool worker; default 5, which MATTA
            %  supports.  The six default arms then run as five at once and one after.

            setenv("PROJECT_FOLDER", "CCIR_01211")

            path = string(getenv("ITERSERIES_LM_PATH"));
            this.assumeTrue(strlength(path) > 0 && isfolder(path), ...
                "ITERSERIES_LM_PATH is not set to a listmode folder; nothing was reconstructed")
            iters = [4 8 16];
            if ~isempty(getenv("ITERSERIES_ITERS"))
                iters = str2num(getenv("ITERSERIES_ITERS")); %#ok<ST2NM>
            end
            n_proc = 5;
            if ~isempty(getenv("ITERSERIES_N_PROC"))
                n_proc = str2double(getenv("ITERSERIES_N_PROC"));
            end
            if n_proc > 1 && isempty(gcp('nocreate'))
                parpool(n_proc)
            end
            tic
            report = mlsiemens.BrainMoCo2.create_iteration_series( ...
                path, tracer="co", iters=iters, psfs=[1 0], taus=290, n_proc=n_proc);
            toc
            this.verifyTrue(all(report.status == "built"), strjoin(report.tag + " " + report.status, "; "))
        end
        function test_BMC_create_short_frame_series_ho(this)
            %% Short-frame series on one human [15O]water scan:  three 10-s frames at the bolus
            %  and three in the tail, each at 4, 8, 16 iterations with PSF on and off.
            %  Set SHORTSERIES_LM_PATH to the scan's listmode folder, e.g.,
            %  D:\CCIR_01211\sourcedata\sub-<sub>\ses-<yyyyMMddHHmmss>\lm-ho, before running:
            %      setenv("SHORTSERIES_LM_PATH", "...")
            %      runtests("mlsiemens_unittest.Test_JSReconBuilder_Win", ...
            %          ProcedureName="test_BMC_create_short_frame_series_ho")
            %  Optional SHORTSERIES_STARTS, window starts in s from the start of listmode;
            %  default "5 60", chosen for a bolus whose 10-s frame peaks at 15-25 s.
            %  Optional SHORTSERIES_TRACER (default "ho"), SHORTSERIES_ITERS, and
            %  SHORTSERIES_N_PROC, the number of e7 recons run at once (default 5).
            %  The 12 default arms then run as five at once.

            setenv("PROJECT_FOLDER", "CCIR_01211")

            path = string(getenv("SHORTSERIES_LM_PATH"));
            this.assumeTrue(strlength(path) > 0 && isfolder(path), ...
                "SHORTSERIES_LM_PATH is not set to a listmode folder; nothing was reconstructed")
            starts = [5 60];
            if ~isempty(getenv("SHORTSERIES_STARTS"))
                starts = str2num(getenv("SHORTSERIES_STARTS")); %#ok<ST2NM>
            end
            tracer = "ho";
            if ~isempty(getenv("SHORTSERIES_TRACER"))
                tracer = string(getenv("SHORTSERIES_TRACER"));
            end
            iters = [4 8 16];
            if ~isempty(getenv("SHORTSERIES_ITERS"))
                iters = str2num(getenv("SHORTSERIES_ITERS")); %#ok<ST2NM>
            end
            n_proc = 5;
            if ~isempty(getenv("SHORTSERIES_N_PROC"))
                n_proc = str2double(getenv("SHORTSERIES_N_PROC"));
            end
            if n_proc > 1 && isempty(gcp('nocreate'))
                parpool(n_proc)
            end
            tic
            report = mlsiemens.BrainMoCo2.create_short_frame_series( ...
                path, tracer=tracer, starts=starts, iters=iters, psfs=[1 0], taus=[10 10 10], n_proc=n_proc);
            toc
            this.verifyTrue(all(report.status == "built"), strjoin(report.tag + " " + report.status, "; "))
            % reported, not asserted:  which corrections e7 applied is what this run is to show
            disp(report(:, ["tag", "corrections"]))
        end
        function test_BMC_build_co_robust(this)
            %% Addressing failed recons with brain moco making frame alignments worse.
            %
            % "sourcedata/sub-<sub>/ses-<yyyyMMddHHmmss>/pet/sub-<sub>_ses-<yyyyMMddHHmmss>_trc-co_proc-delay0-BrainMoCo2-createNiftiMovingAvgFrames.nii.gz"
            % "sourcedata/sub-<sub>/ses-<yyyyMMddHHmmss>/pet/sub-<sub>_ses-<yyyyMMddHHmmss>_trc-co_proc-delay0-BrainMoCo2-createNiftiMovingAvgFrames.nii.gz"
            % "sourcedata/sub-<sub>/ses-<yyyyMMddHHmmss>/pet/sub-<sub>_ses-<yyyyMMddHHmmss>_trc-co_proc-delay0-BrainMoCo2-createNiftiMovingAvgFrames.nii.gz"
            % "sourcedata/sub-<sub>/ses-<yyyyMMddHHmmss>/pet/sub-<sub>_ses-<yyyyMMddHHmmss>_trc-co_proc-delay0-BrainMoCo2-createNiftiMovingAvgFrames.nii.gz"

            setenv("PROJECT_FOLDER", "CCIR_01211")

            subs_sess = [ ...
                "sub-" + mlsiemens.SiteConfig.id("sub_06") + "/ses-" + mlsiemens.SiteConfig.id("ses_17"), ...
                "sub-" + mlsiemens.SiteConfig.id("sub_07") + "/ses-" + mlsiemens.SiteConfig.id("ses_47"), ...
                "sub-" + mlsiemens.SiteConfig.id("sub_13") + "/ses-" + mlsiemens.SiteConfig.id("ses_54"), ...
                "sub-" + mlsiemens.SiteConfig.id("sub_16") + "/ses-" + mlsiemens.SiteConfig.id("ses_26"), ...
                "sub-" + mlsiemens.SiteConfig.id("sub_21") + "/ses-" + mlsiemens.SiteConfig.id("ses_16")];

            for sidx = 1:length(subs_sess)
                sub_ses = subs_sess(sidx);
                lmpath = fullfile("D:", "CCIR_01211", "sourcedata", sub_ses, "lm");
                tracer = "co";
                taus = 60*ones(1,5);
                time_delay = 0;
                dt = 60;

                tic
                mlsiemens.BrainMoCo2.create_moving_average( ...
                    lmpath, tracer=tracer, taus=taus, time_delay=time_delay, dt=dt);
                toc
            end
        end
        function test_BMC_build_sub_oo(this)
            if isempty(gcp('nocreate'))
                parpool(8)
            end

            % all oxygens in pos 2 & 3
            subs = ["sub-" + mlsiemens.SiteConfig.id("sub_19"), "sub-" + mlsiemens.SiteConfig.id("sub_24"), "sub-" + mlsiemens.SiteConfig.id("sub_25")];
            sess = ["ses-" + mlsiemens.SiteConfig.id("ses_20"), "ses-" + mlsiemens.SiteConfig.id("ses_28"), "ses-" + mlsiemens.SiteConfig.id("ses_23")]; % first oo
            for si = 1:length(subs)
                tic
                pwd0 = pushd(fullfile("D:\CCIR_01211\sourcedata", subs(si), sess(si), "lm"));
                bmc = mlsiemens.BrainMoCo2(source_lm_path=pwd);
                bmc.build_sub();
                clear bmc
                ls(fullfile("S:\Singularity\CCIR_01211\sourcedata", subs(si)))
                popd(pwd0);
                toc
            end
        end
        function test_BMC_build_all(this)

            setenv("PROJECT_FOLDER", "CCIR_01211")

            src_dir = fullfile("D:", "CCIR_01211", "sourcedata");
            cd(src_dir);

            mglobbed_sub_dir = mglob(fullfile(src_dir, "sub-1082*"));
            %mglobbed_sub_dir = mglob(fullfile(src_dir, "sub-<sub>"));  % test single sub
            %mglobbed_sub_dir = fullfile(src_dir, "sub-" + ["<sub>", "<sub>", "<sub>"]);
            for sub_dir = mglobbed_sub_dir
                try
                    lm_dirs = mglob(fullfile(sub_dir, "ses-*", "lm"));
                    if isempty(lm_dirs); continue; end
                    lm_dir = lm_dirs(1);
                    tic
                    bmc = mlsiemens.BrainMoCo2(source_lm_path=lm_dir);
                    bmc.build_sub(tracers=["co", "oc", "oo", "ho", "fdg"], clean_up=true);
                    toc
                catch ME
                    handwarning(ME)
                end
            end
        end
        function test_BMC_build_all_fdg(this)

            src_dir = fullfile("D:", "CCIR_01211", "sourcedata");
            cd(src_dir);

            mglobbed_sub_dir = mglob(fullfile(src_dir, "sub-1082*"));
            %mglobbed_sub_dir = mglob(fullfile(src_dir, "sub-<sub>"));  % test single sub
            %mglobbed_sub_dir = fullfile(src_dir, "sub-" + ["<sub>", "<sub>", "<sub>"]);
            for sub_dir = mglobbed_sub_dir
                try
                    lm_dirs = mglob(fullfile(sub_dir, "ses-*", "lm"));
                    if isempty(lm_dirs); continue; end
                    lm_dir = lm_dirs(1);
                    tic
                    bmc = mlsiemens.BrainMoCo2(source_lm_path=lm_dir);
                    bmc.build_sub(tracers="fdg", clean_up=true);
                    toc
                catch ME
                    handwarning(ME)
                end
            end
        end
        function test_BMC_build_fdg_stragglers(this)

            setenv("PROJECT_FOLDER", "CCIR_01211");

            % from 0 & 300 sec:
            % sub-<sub>/ses-<yyyyMMddHHmmss>, sub-<sub>/ses-<yyyyMMddHHmmss>, sub-<sub>/ses-<yyyyMMddHHmmss>[*], sub-<sub>/ses-<yyyyMMddHHmmss>, sub-<sub>/ses-<yyyyMMddHHmmss>, 
            % from 300 sec:  
            % sub-<sub>/ses-<yyyyMMddHHmmss>, sub-<sub>/ses-<yyyyMMddHHmmss>[*], sub-<sub>/ses-<yyyyMMddHHmmss>[*],
            % sub-<sub>/ses-<yyyyMMddHHmmss>[*]
            %
            % * are under repair

            subs_sess = [ ...
                "sub-" + mlsiemens.SiteConfig.id("sub_07") + "/ses-" + mlsiemens.SiteConfig.id("ses_48"), "sub-" + mlsiemens.SiteConfig.id("sub_08") + "/ses-" + mlsiemens.SiteConfig.id("ses_15"), "sub-" + mlsiemens.SiteConfig.id("sub_09") + "/ses-" + mlsiemens.SiteConfig.id("ses_46"), ...
                "sub-" + mlsiemens.SiteConfig.id("sub_11") + "/ses-" + mlsiemens.SiteConfig.id("ses_52"), "sub-" + mlsiemens.SiteConfig.id("sub_12") + "/ses-" + mlsiemens.SiteConfig.id("ses_44"), ...
                "sub-" + mlsiemens.SiteConfig.id("sub_22") + "/ses-" + mlsiemens.SiteConfig.id("ses_45"), "sub-" + mlsiemens.SiteConfig.id("sub_26") + "/ses-" + mlsiemens.SiteConfig.id("ses_49"), ...
                "sub-" + mlsiemens.SiteConfig.id("sub_37") + "/ses-" + mlsiemens.SiteConfig.id("ses_55")];
            tis = {1:2, 1:2, 1:2, 1:2, 1:2, 1:2, 1:2, 1:2};

            for sidx = 1:length(subs_sess)
                sub_ses = subs_sess(sidx);
                paths = [ ...
                    fullfile("D:", "CCIR_01211", "sourcedata", sub_ses, "lm"), ...
                    fullfile("D:", "CCIR_01211", "sourcedata", sub_ses, "lm")];
                tracers = ["fdg", "fdg"];
                taus = {10*ones(1,30), 300*ones(1,11)};
                time_delay = [0, 300];
                dt = [1, 300];
                for ti = tis{sidx}  % 1:2
                    pwd0 = pushd(paths(ti));
                    tic
                    mlsiemens.BrainMoCo2.create_moving_average( ...
                        paths(ti), tracer=tracers(ti), taus=taus{ti}, time_delay=time_delay(ti), dt=dt(ti));
                    toc
                    popd(pwd0);
                end
            end
        end
        function test_BMC_build_fdg_delay300(this)

            setenv("PROJECT_FOLDER", "CCIR_01211");

            sub_ses = "sub-" + mlsiemens.SiteConfig.id("sub_32") + "/ses-" + mlsiemens.SiteConfig.id("ses_58");
            paths = fullfile("D:", "CCIR_01211", "sourcedata", sub_ses, "lm");
            tracers = "fdg";
            taus = 300*ones(1,9);  % only 3110 sec of LM available
            time_delay = 300;
            dt = 60;

            pwd0 = pushd(paths);
            tic
            mlsiemens.BrainMoCo2.create_moving_average( ...
                paths, tracer=tracers, taus=taus, time_delay=time_delay, dt=dt);
            toc
            popd(pwd0);
        end
        function test_BMC_build_fdg_delay30(this)

            setenv("PROJECT_FOLDER", "CCIR_01211");

            sub_ses = "sub-" + mlsiemens.SiteConfig.id("sub_03") + "/ses-" + mlsiemens.SiteConfig.id("ses_01");
            paths = fullfile("D:", "CCIR_01211", "sourcedata", sub_ses, "lm");
            tracers = "oo";
            taus = 20*ones(1,4);
            time_delay = 30;
            dt = 20;

            pwd0 = pushd(paths);
            tic
            mlsiemens.BrainMoCo2.create_moving_average( ...
                paths, tracer=tracers, taus=taus, time_delay=time_delay, dt=dt);
            toc
            popd(pwd0);
        end
        function test_BMC_build_ho_single(this)
            
            setenv("PROJECT_FOLDER", "CCIR_01211");

            sub_ses = "sub-" + mlsiemens.SiteConfig.id("sub_04") + "/ses-" + mlsiemens.SiteConfig.id("ses_43");
            paths = fullfile("D:", "CCIR_01211", "sourcedata", sub_ses, "lm");
            tracers = "ho";
            taus = 10*ones(1,11);
            time_delay = 0;
            dt = 1;

            pwd0 = pushd(paths);
            tic
            mlsiemens.BrainMoCo2.create_moving_average( ...
                paths, tracer=tracers, taus=taus, time_delay=time_delay, dt=dt);
            toc
            popd(pwd0);
        end
        function test_BMC_build_niftis(this)

            setenv("PROJECT_FOLDER", "CCIR_01211")

            src_dir = fullfile("D:", "CCIR_01211", "sourcedata");
            cd(src_dir);

            %mglobbed_sub_dir = mglob(fullfile(src_dir, "sub-1083*"));
            mglobbed_sub_dir = mglob(fullfile(src_dir, "sub-" + mlsiemens.SiteConfig.id("sub_14")));  % test single sub
            for sub_dir = mglobbed_sub_dir
                try
                    lm_dirs = mglob(fullfile(sub_dir, "ses-*", "lm"));
                    if isempty(lm_dirs); continue; end
                    lm_dir = lm_dirs(1);
                    tic
                    bmc = mlsiemens.BrainMoCo2(source_lm_path=lm_dir);
                    bmc.build_sub( ...
                        tracers=["co", "oc", "oo", "ho"], ...
                        clean_up=false, ...
                        nifti_only=true, ...
                        reuse_source_sub_table=true);
                    toc
                catch ME
                    handwarning(ME)
                end
            end
        end
        function test_BMC_build_clean(this)

            setenv("PROJECT_FOLDER", "CCIR_01211")

            src_dir = fullfile("D:", "CCIR_01211", "sourcedata");
            cd(src_dir);

            %mglobbed_sub_dir = mglob(fullfile(src_dir, "sub-1083*"));
            mglobbed_sub_dir = mglob(fullfile(src_dir, "sub-" + mlsiemens.SiteConfig.id("sub_14")));  % test single sub
            for sub_dir = mglobbed_sub_dir
                lm_dir = mglob(fullfile(sub_dir, "ses-*", "lm*"));  % single lm dir needed by ctor
                assert(isfolder(lm_dir(1)))
                bmc = mlsiemens.BrainMoCo2(source_lm_path=lm_dir(1));
                bmc.build_clean(tag="-start", starts=0, deep=false);
            end
        end
        function test_BMC_build_sub(this)
            % single subject

            setenv("PROJECT_FOLDER", "CCIR_01211")

            tic
            pwd0 = pushd("D:\CCIR_01211\sourcedata\sub-" + mlsiemens.SiteConfig.id("sub_03"));
            for mg = mglob(fullfile("ses-*", "lm"))
                bmc = mlsiemens.BrainMoCo2(source_lm_path=fullfile(pwd, mg));
                bmc.build_sub();
            end
            ls("V:\jjlee\Singularity\CCIR_01211\sourcedata\sub-" + mlsiemens.SiteConfig.id("sub_03"))
            popd(pwd0);
            toc
        end
        function test_BMC_build_sub_single_lm(this)
            % single subject

            setenv("PROJECT_FOLDER", "CCIR_01211")

            tic
            pwd0 = pushd("D:\CCIR_01211\sourcedata\sub-" + mlsiemens.SiteConfig.id("sub_27") + "\ses-" + mlsiemens.SiteConfig.id("ses_33") + "\lm");
            bmc = mlsiemens.BrainMoCo2(source_lm_path=pwd);
            bmc.build_sub(ses0=2, sesF=3);
            ls("S:\Singularity\CCIR_01211\sourcedata\sub-" + mlsiemens.SiteConfig.id("sub_27"))
            popd(pwd0);
            toc
        end
        function test_BMC_create_moving_average_single_start(this)
            % single subject

            error("mlsiemens:NotImplementedError", stackstr())

            setenv("PROJECT_FOLDER", "CCIR_01211")

            source_ses_path = "D:\CCIR_01211\sourcedata\sub-" + mlsiemens.SiteConfig.id("sub_06") + "\ses-" + mlsiemens.SiteConfig.id("ses_18");
            source_lm_path = fullfile(source_ses_path, "lm-oo1");
            cd(source_lm_path);
            
            opts.starts = {[0 1 2 3 4 5 6 7 8 9], 0};
            opts.taus = {[10 10 10], [20 20 20 20]};
            opts.time_delay = 0;
            opts.tracer = "oo";
            opts.tag = "-start";
            opts.tag0 = "-start0";

            for parti = 1:length(opts.taus)
                try
                    [starts,taus] = mlsiemens.BrainMoCo2.expand_starts( ...
                        opts.starts{parti}, opts.taus{parti}, time_delay=opts.time_delay, dt=1);

                    % mlsiemens.BrainMoCo2.create_v_moving_average( ...
                    %     source_lm_path, ...
                    %     tag="-start", ...
                    %     taus=taus, ...
                    %     starts=starts, ...
                    %     coarsening_time=3600, ...
                    %     tracer="oo", ...
                    %     do_jsr=false, ...
                    %     do_bmc=true);
                catch ME
                    disp(ME)
                end


                si = 8;  % start offset
                try
                    obj = mlsiemens.BrainMoCo2.create_tagged(source_lm_path, tag=opts.tag, starts=starts(si));
                    [lmframes,skip] = mlsiemens.BrainMoCo2.mat2lmframes(taus, start=starts(si));
                    obj.build_scan( ...
                        LMFrames=lmframes, Skip=skip, tracer=opts.tracer, tag=opts.tag, tag0=opts.tag0, starts=starts(si), ...
                        do_jsr=false, do_bmc=true);
                catch ME
                    handwarning(ME)
                end
            end
        end
        function test_BMC_create_crosscal_bottle(this)
            %% recon of sub-<sub>'s cross-calibration bottle ([18F]FDG in tap water), staged by
            %  test_BMCBuilder_build_crosscal and copied to MATTA with scp -O -r -p.
            %  Listmode:  305 s; e7 decay-corrects to that start.
            %  Moving averages 10 x 29 x 10 s cover 0-299 s; the static frame covers 0-300 s.
            %  Run on MATTA; ~1 h with parpool(5).

            this.crosscal_recon(fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_29"), "ses-" + mlsiemens.SiteConfig.id("ses_10"), "lm"));
        end
        function test_BMC_create_crosscal_manifest(this)
            %% recon on MATTA of each phantom in env SUBS (space-separated), located through
            %  the site configuration's crosscal_phantoms.csv, which must mark it staged; the session must already be
            %  copied from vglab2 to D:\CCIR_01211\sourcedata.  ~1.5 h per phantom with parpool(5).

            subs = split(string(getenv("SUBS")))';
            subs = subs(strlength(subs) > 0);
            this.assumeNotEmpty(subs, "set env SUBS, e.g. SUBS=<sub>")
            T = mlsiemens.BrainMoCoBuilder.read_crosscal_manifest();
            for s = subs
                r = T(T.sub == s, :);
                this.assertNotEmpty(r, "no manifest row for " + s)
                this.assertEqual(r.status, "staged", s)
                this.crosscal_recon(fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + s, "ses-" + r.ses, "lm"));
            end
        end
        function test_BMC_create_fdg_phantom(this)

            setenv("PROJECT_FOLDER", "CCIR_01211")

            if isempty(gcp('nocreate'))
                parpool(2)
            end

            % calib. phantom
            % pwd0 = pushd("D:\CCIR_01211\sourcedata\sub-<sub>\ses-<yyyyMMddHHmmss>\lm");
            % tic
            % mlsiemens.BrainMoCo2.create_fdg_phantom(pwd);
            % toc
            % popd(pwd0);
            % Elapsed time is 3148.839220 seconds for 54 cumulative, N_PROC == 5, parpool(5).
            % Elapsed time is ~ 2580 seconds for 5*29 moving average frames, N_PROC == 5, parpool(5).

            paths = [ ...
                fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_24"), "ses-" + mlsiemens.SiteConfig.id("ses_30"), "lm-fdg"), ...
                fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_25"), "ses-" + mlsiemens.SiteConfig.id("ses_25"), "lm-fdg"), ...
                fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_27"), "ses-" + mlsiemens.SiteConfig.id("ses_36"), "lm-fdg"), ...
                fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_33"), "ses-" + mlsiemens.SiteConfig.id("ses_41"), "lm-fdg")];
            for idx = 1:length(paths)
                apath = paths(idx);
                pwd0 = pushd(apath);
                tic                 
                mlsiemens.BrainMoCo2.create_fdg_phantom(apath);  
                toc
                popd(pwd0);
            end
        end

        function test_BMC_build_clean_co(this)
            pth = fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_44"), "ses-" + mlsiemens.SiteConfig.id("ses_12"), "lm-co");
            pwd0 = pushd(pth);
            bmc = mlsiemens.BrainMoCo2(source_lm_path=pth);
            bmc.build_clean(deep=true);
            popd(pwd0);
        end
        function test_BMC_build_clean_oo2(this)
            pth = fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_29"), "ses-" + mlsiemens.SiteConfig.id("ses_08"), "lm-oo2");
            pwd0 = pushd(pth);
            bmc = mlsiemens.BrainMoCo2(source_lm_path=pth);
            for idx = [0:9,30:49]
                bmc.build_clean(starts=idx);
            end
            popd(pwd0);
        end
        function test_BMC_create_sub_table(this)
            pth = fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_33"), "ses-" + mlsiemens.SiteConfig.id("ses_40"), "lm");
            bmc2 = mlsiemens.BrainMoCo2(source_lm_path=pth);
            bmc2.build_sub_table()
        end
        function test_BMC_create_co_alt(this)
            paths = fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_30"), "ses-" + mlsiemens.SiteConfig.id("ses_12"), "lm-co");
            tracers = "co";
            taus = {10*ones(1,29)};
            pwd0 = pushd(paths);
            tic                 
            mlsiemens.BrainMoCo2.create_moving_average(paths, tracer=tracers, taus=taus{1}, nifti_only=true);
            toc
            popd(pwd0);
        end
        function test_BMC_create_fdg_alt(this)
            paths = fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_30"), "ses-" + mlsiemens.SiteConfig.id("ses_13"), "lm-fdg");
            tracers = "fdg";
            taus = {10*ones(1,329)};
            pwd0 = pushd(paths);
            tic                 
            mlsiemens.BrainMoCo2.create_moving_average(paths, tracer=tracers, taus=taus{1}, nifti_only=true);
            toc
            popd(pwd0);
        end
        function test_BMC_create_fdg_alt2(this)
            paths = fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_33"), "ses-" + mlsiemens.SiteConfig.id("ses_40"), "lm-fdg");
            tracers = "fdg";
            taus = 20*ones(1, 165);
            time_delay = 300;
            starts = 0;

            pwd0 = pushd(paths);
            tic                 
            mlsiemens.BrainMoCo2.create_moving_average( ...
                paths, tracer=tracers, taus=taus, time_delay=time_delay, starts=starts);
            toc
            popd(pwd0);
        end
        function test_BMC_create_co(this)
            paths = fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_29"), "ses-" + mlsiemens.SiteConfig.id("ses_05"), "lm-co");
            tracers = "co";
            taus = {10*ones(1,29)};
            pwd0 = pushd(paths);
            tic                 
            mlsiemens.BrainMoCo2.create_moving_average(paths, tracer=tracers, taus=taus{1});
            toc
            popd(pwd0);
        end
        
        function test_BMC_create_oo(this)
            paths = fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_07"), "ses-" + mlsiemens.SiteConfig.id("ses_47"), "lm");
            tracers = "oo";
            taus = {20*ones(1,4), 10*ones(1,3)};
            time_delay = [30, 0];
            dt = [20, 1];

            for ti = 1:2
                pwd0 = pushd(paths);
                tic
                mlsiemens.BrainMoCo2.create_moving_average( ...
                    paths, tracer=tracers, taus=taus{ti}, time_delay=time_delay(ti), dt=dt(ti));
                toc
                popd(pwd0);
            end
        end

        function test_BMC_create_ho(this)
            paths = fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_29"), "ses-" + mlsiemens.SiteConfig.id("ses_07"), "lm-ho");
            tracers = "ho";
            taus = {10*ones(1,11)};
            pwd0 = pushd(paths);
            tic                 
            mlsiemens.BrainMoCo2.create_moving_average(paths, tracer=tracers, taus=taus{1});
            toc
            popd(pwd0);
        end
        function test_BMC_create_oo2(this)
            paths = [ ...
                fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_29"), "ses-" + mlsiemens.SiteConfig.id("ses_08"), "lm-oo2"), ...                
                fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_29"), "ses-" + mlsiemens.SiteConfig.id("ses_08"), "lm-oo2")];                
            tracers = ["oo", "oo"]; 
            taus = {20*ones(1,4), 10*ones(1,3)}; %10*ones(1,359)};
            time_delay = [30, 0];
            for ti = 1:length(paths)
                pwd0 = pushd(paths(ti));
                tic                 
                mlsiemens.BrainMoCo2.create_moving_average( ...
                    paths(ti), tracer=tracers(ti), taus=taus{ti}, time_delay=time_delay(ti));
                toc
                popd(pwd0);
            end
         
            %mlsiemens.BrainMoCo2.create_simple( ...
            %    pwd, tracer="oo", taus=[3*ones(1,23) 5*ones(1,6) 10*ones(1,8) 30*ones(1,4)]);

            % Elapsed time is 6974.721815 seconds for moving-average (with drop-outs).
            % Elapsed time is 1389.936770 seconds for 2 cumulative, N_PROC == 5
            % Elapsed time is 2662.566290 seconds for 5 cumulative, N_PROC == 5
            % Elapsed time is 4482.024104 seconds for 10 moving-average, N_PROC == 5, parpool(5)
            % Elapsed time is 4289.807903 seconds for 5*29 moving average frames, N_PROC == 5, parpool(5). 
            % Elapsed time is 6856.532406 seconds for moving average frames N_PROC == 10, parpool(10).
        end
        function test_BMC_create_fdg(this)
            paths = [ ...
                fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_29"), "ses-" + mlsiemens.SiteConfig.id("ses_09"), "lm-fdg"), ...
                fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_29"), "ses-" + mlsiemens.SiteConfig.id("ses_09"), "lm-fdg")];
            tracers = ["fdg", "fdg"];
            taus = {10*ones(1,29), 10*ones(1,329)};
            time_delay = [0, 300];
            dt = [1, 10];
            for ti = 2:2 %1:length(paths)
                pwd0 = pushd(paths(ti));
                tic                 
                mlsiemens.BrainMoCo2.create_moving_average( ...
                    paths(ti), tracer=tracers(ti), taus=taus{ti}, time_delay=time_delay(ti), dt=dt(ti));
                toc
                popd(pwd0);
            end
        end
        function test_BMC_create_moving_average_agi(this)
            
            % parpool(mlsiemens.BrainMoCo2.N_PROC)

            % fullfile("D:", "CCIR_01211", "sourcedata", "sub-<sub>", "ses-<yyyyMMddHHmmss>", "lm-co"), ...
            % fullfile("D:", "CCIR_01211", "sourcedata", "sub-<sub>", "ses-<yyyyMMddHHmmss>", "lm-ho"), ...
            paths = [ ...
                fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_29"), "ses-" + mlsiemens.SiteConfig.id("ses_08"), "lm-oo2"), ...                
                fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_29"), "ses-" + mlsiemens.SiteConfig.id("ses_08"), "lm-oo2")];
                %fullfile("D:", "CCIR_01211", "sourcedata", "sub-<sub>", "ses-<yyyyMMddHHmmss>", "lm-fdg")];
            tracers = ["oo", "oo"]; % "fdg", "co", "ho", 
            % 10*ones(1,29), ...
            % 10*ones(1,11), ...
            taus = { ...
                20*ones(1,4), 10*ones(1,3)};
                %10*ones(1,359)};
            time_delay = [30, 0];
            for ti = 1:length(paths)
                tic
                mlsiemens.BrainMoCo2.create_moving_average( ...
                    paths(ti), tracer=tracers(ti), taus=taus{ti}, time_delay=time_delay(ti));
                toc
            end
        end
        function test_BMC_create_simple_agi(this)
            
            if isempty(gcp('nocreate'))
                parpool(mlsiemens.BrainMoCo2.N_PROC)
            end

            paths = [ ...
                fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_29"), "ses-" + mlsiemens.SiteConfig.id("ses_05"), "lm-co"), ...
                fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_29"), "ses-" + mlsiemens.SiteConfig.id("ses_06"), "lm-oo1"), ...
                fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_29"), "ses-" + mlsiemens.SiteConfig.id("ses_07"), "lm-ho"), ...
                fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_29"), "ses-" + mlsiemens.SiteConfig.id("ses_08"), "lm-oo2"), ...
                fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_29"), "ses-" + mlsiemens.SiteConfig.id("ses_09"), "lm-fdg")];
            tracers = ["co", "oo", "ho", "oo", "fdg"];
            taus = { ...
                [3*ones(1,23) 5*ones(1,6) 10*ones(1,8) 30*ones(1,4)], ...
                [3*ones(1,23) 5*ones(1,6) 10*ones(1,8) 30*ones(1,4)], ...
                [3*ones(1,23) 5*ones(1,6) 10*ones(1,8) 30*ones(1,4)], ...
                [3*ones(1,23) 5*ones(1,6) 10*ones(1,8) 30*ones(1,4)], ...
                [3*ones(1,23) 5*ones(1,6) 10*ones(1,8) 30*ones(1,4) 300*ones(1,11)]};
            tic
            parfor (ti = 1:5, mlsiemens.BrainMoCo2.N_PROC)
                mlsiemens.BrainMoCo2.create_simple( ...
                    paths(ti), tracer=tracers(ti), taus=taus{ti});
            end
            toc
            % Elapsed time is 4629.934149 seconds.

            % co
            % pwd0 = pushd(fullfile( ...
            %     "D:", "CCIR_01211", "sourcedata", "sub-<sub>", "ses-<yyyyMMddHHmmss>", "lm"));
            % tic
            % mlsiemens.BrainMoCo2.create_co(pwd);
            % toc
            % popd(pwd0);
            % Elapsed time is 10988.011654 seconds for cumul2frames.
            % Elapsed time is 3075.282301 seconds for moving average frames.

            % oo
            % pwd0 = pushd("D:\CCIR_01211\sourcedata\sub-<sub>\ses-<yyyyMMddHHmmss>\lm");
            % tic
            % mlsiemens.BrainMoCo2.create_simple(pwd, tracer="oo");
            % toc
            % popd(pwd0);
            % Elapsed time is 29512.260563 seconds.

            % ho
            % pwd0 = pushd(fullfile( ...
            %     "D:", "CCIR_01211", "sourcedata", "sub-<sub>", "ses-<yyyyMMddHHmmss>", "lm"));
            % tic
            % mlsiemens.BrainMoCo2.create_simple(pwd, tracer="ho");
            % toc
            % popd(pwd0);
            % Elapsed time is 7146.333194 seconds.

            % oo
            % pwd0 = pushd(fullfile( ...
            %     "D:", "CCIR_01211", "sourcedata", "sub-<sub>", "ses-<yyyyMMddHHmmss>", "lm"));
            % tic
            % mlsiemens.BrainMoCo2.create_simple(pwd, tracer="oo");
            % toc
            % popd(pwd0);
            % Elapsed time is 11010.605297 seconds.

            % fdg
            % pwd0 = pushd(fullfile( ...
            %     "D:", "CCIR_01211", "sourcedata", "sub-<sub>", "ses-<yyyyMMddHHmmss>", "lm"));
            % tic
            % mlsiemens.BrainMoCo2.create_simple(pwd, tracer="fdg", ...
            %     taus=[5*ones(1,24) 20*ones(1,9) 60*ones(1,10) 300*ones(1,9)]);
            % toc
            % popd(pwd0);
            % Elapsed time is 40264.135840 seconds.
        end
        function test_BMC_repair_empty_frames(this)
            nii = fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_29"), "ses-" + mlsiemens.SiteConfig.id("ses_06"), ...
                "sub-" + mlsiemens.SiteConfig.id("sub_29") + "_ses-" + mlsiemens.SiteConfig.id("ses_06") + "_trc-oo_proc-BrainMoCo2-createNiftiMovingAvgFrames.nii.gz");
            nii1 = fullfile("D:", "CCIR_01211", "sourcedata", "sub-" + mlsiemens.SiteConfig.id("sub_29"), "ses-" + mlsiemens.SiteConfig.id("ses_06"), ...
                "sub-" + mlsiemens.SiteConfig.id("sub_29") + "_ses-" + mlsiemens.SiteConfig.id("ses_06") + "_trc-oo_proc-Conventional-createNiftiMovingAvgFrames.nii.gz");
            
            tic
            nii = mlsiemens.BrainMoCo2.repair_empty_frames(nii, nii1);
            toc
            
            nii.view
        end
        function test_build_niftis(this)
            lm_path = "D:\CCIR_01211\sourcedata\sub-" + mlsiemens.SiteConfig.id("sub_33") + "\ses-" + mlsiemens.SiteConfig.id("ses_42") + "\lm";
            ses_path = myfileparts(lm_path);
            static_dcm_path = fullfile(ses_path, "lm-StaticBMC", "lm-BMC-LM-00-ac_mc_000_000.v-DICOM");
            dyn_dcm_path = fullfile(ses_path, "lm-DynamicBMC", "lm-BMC-LM-00-dynamic-DICOM");
            pet_path = strrep(lm_path, "lm", "pet");

            s.dt = datetime(2023,2,27,13,41,49); % struct of LM info
            s.ct = fullfile(lm_path, "CT");
            s.norm = fullfile(lm_path, mlsiemens.SiteConfig.id("lm_file_02"));
            s.lm = fullfile(lm_path, mlsiemens.SiteConfig.id("lm_file_03"));
            s.id = "2.0.223540115";

            pwd0 = pushd(pet_path);
            mlsiemens.BrainMoCoBuilder.dcm2niix(static_dcm_path, f="sub-%n_ses-%t_trc-oo_proc-bmc-lm-00-static_pet", w=1); % clobber
            delete(myfileparts(static_dcm_path))
            mlsiemens.BrainMoCoBuilder.dcm2niix(dyn_dcm_path, f="sub-%n_ses-%t_trc-oo_proc-bmc-lm-00-dyn_pet", w=1); % clobber
            delete(myfileparts(dyn_dcm_path))
            popd(pwd0);
        end
        function test_createNiftiMovingAvgRepair(this)
            sub = "sub-" + mlsiemens.SiteConfig.id("sub_29");
            ses = "ses-" + mlsiemens.SiteConfig.id("ses_08");
            mlsiemens.BrainMoCo2.createNiftiMovingAvgRepair(sub, ses);
        end
        function test_cumul2frames(this)
            a = [0 1e3 1e4 5e4 10e4 7e4 6e4 5e4 4e4 3e4 linspace(20e3, 10e3, 10) linspace(10e3, 5e3, 10)]; % len ~ 30
            a = a + 1e4*rand(1,30);
            a(a<0) = 5e3;
            taus = [ones(1,20) 10*ones(1,10)];
            timesMid = cumsum(taus) - taus/2;
            alpha_bar = zeros(1,30);
            alpha = zeros(1,30);
            for i = 1:30
                T = sum(taus(i:30));
                alpha_bar(i) = sum(taus(i:30).*a(i:30))/T; % time-interval averages
                alpha(i) = sum(taus(i:30).*a(i:30));
            end

            figure;
            plot(timesMid, a)
            legend("a")
            xlabel("times (s)")
            ylabel("activity density (Bq/mL)")

            figure; 
            plot(timesMid, alpha_bar)
            legend("bar \alpha")
            xlabel("times (s)")
            ylabel("activity density (Bq/mL)")

            figure; 
            ic_alpha_bar = mlfourd.ImagingContext2(alpha_bar);
            ic_a_hat = mlsiemens.BrainMoCo2.cumul2frames(ic_alpha_bar, taus=taus);
            a_hat = ic_a_hat.imagingFormat.img;
            plot(timesMid, a, timesMid, alpha_bar, timesMid, a_hat);            
            legend(["a", "bar \alpha", "a hat"], Interpreter="tex")
            xlabel("times (s)")
            ylabel("activity density (Bq/mL)")
        end
        function test_cumul2frames_2D(this)
            a = [0 1e3 1e4 5e4 10e4 7e4 6e4 5e4 4e4 3e4 linspace(20e3, 10e3, 10) linspace(10e3, 5e3, 10)]; % len ~ 30
            %a = [a; a; a; a];
            a = a + 1e4*rand(4,30);
            a(a<0) = 5e3;
            taus = [ones(1,20) 10*ones(1,10)];
            timesMid = cumsum(taus, 2) - taus/2;
            alpha_bar = zeros(4,30);
            alpha = zeros(4,30);
            for i = 1:30
                T = sum(taus(i:30), 2);
                alpha_bar(:, i) = sum(taus(i:30).*(a(:, i:30)./T), 2); % time-interval averages
                alpha(:, i) = sum(taus(i:30).*a(:, i:30), 2);
            end
            
            figure; 
            hold on
            for i = 1:4
                plot(timesMid, a(i,:))
            end
            hold off
            legend(["a", "a", "a", "a"])
            xlabel("times (s)")
            ylabel("activity density (Bq/mL)")

            figure; 
            hold on
            for i = 1:4
                plot(timesMid, alpha_bar(i,:))
            end
            hold off
            legend(["bar \alpha", "bar \alpha", "bar \alpha", "bar \alpha"])
            xlabel("times (s)")
            ylabel("activity density (Bq/mL)")

            figure; 
            ic_alpha_bar = mlfourd.ImagingContext2(alpha_bar);
            ic_a_hat = mlsiemens.BrainMoCo2.cumul2frames(ic_alpha_bar, taus=taus);
            a_hat = ic_a_hat.imagingFormat.img;
            hold on
            for i = 1:4
                plot(timesMid, a(i,:), timesMid, alpha_bar(i,:), timesMid, a_hat(i,:));
            end
            hold off
            legend(["a", "bar \alpha", "a hat", "a", "bar \alpha", "a hat", "a", "bar \alpha", "a hat", "a", "bar \alpha", "a hat"], Interpreter="tex")
            xlabel("times (s)")
            ylabel("activity density (Bq/mL)")
        end
        function test_cumul2frames_4D(this)
            ic = mlfourd.ImagingContext2(this.bar_alpha_smaller_fqfn);
            ic = mlsiemens.BrainMoCo2.cumul2frames4d(ic);
            ic.view()
        end
        function test_diff_cumul(this)
            a = [0 1e3 1e4 5e4 10e4 7e4 6e4 5e4 4e4 3e4 linspace(20e3, 10e3, 10) linspace(10e3, 5e3, 10)]; % len ~ 30
            a = a + 1e4*rand(1,30);
            a(a<0) = 5e3;
            taus = [ones(1,20) 10*ones(1,10)];
            timesMid = cumsum(taus) - taus/2;
            alpha_bar = zeros(1,30);
            alpha = zeros(1,30);
            for i = 1:30
                T = sum(taus(1:i));
                alpha_bar(i) = sum(taus(1:i).*a(1:i))/T; % time-interval averages
                alpha(i) = sum(taus(1:i).*a(1:i));
            end

            figure;
            plot(timesMid, a)

            figure; 
            ic_alpha = mlfourd.ImagingContext2(alpha);
            ic_a_hat = mlsiemens.BrainMoCo2.diff_cumul(ic_alpha, taus=taus);     
            timesMid_ = timesMid(1:end-1);  
            timesMid__ = timesMid(2:end);
            a_hat = ic_a_hat.imagingFormat.img;
            plot(timesMid, a, timesMid, alpha_bar, timesMid, alpha, timesMid_, a_hat, timesMid__, a_hat);            
            legend(["a", "\alpha bar", "\alpha", "a hat", "a(t++) hat"], Interpreter="tex")
            xlabel("times (s)")
            ylabel("activity density (Bq/mL)")
        end
        function test_diff_cumul_time_rev(this)
            a = [0 1e3 1e4 5e4 10e4 7e4 6e4 5e4 4e4 3e4 linspace(20e3, 10e3, 10) linspace(10e3, 5e3, 10)]; % len ~ 30
            a = a + 1e4*rand(1,30);
            a(a<0) = 5e3;
            a__ = flip(a);
            taus = [ones(1,20) 10*ones(1,10)];
            taus__ = flip(taus);
            timesMid = cumsum(taus) - taus/2;
            alpha_bar = zeros(1,30);
            alpha = zeros(1,30);
            for i = 1:30
                T = sum(taus__(1:i));
                alpha_bar(i) = sum(taus__(1:i).*a__(1:i))/T; % time-interval averages
                alpha(i) = sum(taus__(1:i).*a__(1:i));
            end

            figure;
            plot(timesMid, a)

            figure; 
            ic_alpha = mlfourd.ImagingContext2(alpha);
            ic_a_hat = mlsiemens.BrainMoCo2.diff_cumul(ic_alpha, taus=flip(taus));   
            ic_a_hat = flip(ic_a_hat, 2);
            timesMid_ = timesMid(1:end-1);  
            a_hat = ic_a_hat.imagingFormat.img;
            plot(timesMid, a, timesMid, flip(alpha_bar), timesMid, flip(alpha), timesMid_, a_hat);            
            legend(["a", "\alpha bar", "\alpha", "a hat"], Interpreter="tex")
            xlabel("times (s)")
            ylabel("activity density (Bq/mL)")
        end
    end
    
    methods (TestClassSetup)
        function setupJSReconBuilder_Win(this)
            import mlsiemens.*
            %this.testObj_ = BrainMoCoBuilder();
            this.bar_alpha_smaller_fqfn = ...
                fullfile(getenv("SINGULARITY_HOME"), "CCIR_01211", "bar_alpha_smaller.nii.gz");

            setenv("PROJECT_FOLDER", "CCIR_01211")
            
        end
    end
    
    methods (TestMethodSetup)
        function setupJSReconBuilder_WinTest(this)
            this.testObj = this.testObj_;
            this.addTeardown(@this.cleanTestMethod)
            
            assert(~isemptytext(getenv("PROJECT_FOLDER")))
        end
    end
    
    properties (Access = private)
        testObj_
    end
    
    methods (Access = private)
        function cleanTestMethod(this)
        end

        function crosscal_recon(this, lm_path)
            %% e7 recon of one [18F]FDG bottle phantom on MATTA:  moving averages 10 x 29 x 10 s,
            %  a 0-300 s frame (createNiftiSimple) and BMC's whole-listmode static (createNiftiStatic),
            %  then build_clean(); verifies products, sidecars, cleanup and the kept source.

            setenv("SINGULARITY_HOME", "D:")
            setenv("PROJECT_FOLDER", "CCIR_01211")
            this.assumeTrue(isfolder(lm_path), lm_path)
            if isempty(gcp('nocreate'))
                parpool("Processes", 5)  % explicit: MATTA's default profile was the retired CHPC cluster
            end

            tic
            mlsiemens.BrainMoCo2.create_fdg_phantom(lm_path, static_tau=300, clean=true);
            toc

            pet_path = fullfile(myfileparts(lm_path), "pet");
            static = mglob(fullfile(pet_path, "*createNiftiStatic*-static.nii.gz"));
            simple = mglob(fullfile(pet_path, "*createNiftiSimple*-static.nii.gz"));
            moving = mglob(fullfile(pet_path, "*createNiftiMovingAvgFrames.nii.gz"));
            this.verifyNotEmpty(static, pet_path)
            this.verifyNotEmpty(simple, pet_path)
            this.verifyNotEmpty(moving, pet_path)
            for f = [static, simple, moving]
                j = jsondecode(fileread(strrep(f, ".nii.gz", ".json")));
                this.verifyEqual(j.TracerRadionuclide, 'F-18', f)
                this.verifyNotEqual(j.Radiopharmaceutical, 'Oxygen', f)
            end
            if ~isempty(simple)
                j = jsondecode(fileread(strrep(simple(1), ".nii.gz", ".json")));
                this.verifyEqual(j.FrameDuration, 300, simple(1))
                this.verifyTrue(all(j.FramesRead), simple(1))
            end
            this.verifyEmpty(mglob(fullfile(myfileparts(lm_path), "lm-*", "*.ptd")))  % duplicates cleaned
            this.verifyNotEmpty(mglob(fullfile(lm_path, "*LISTMODE*.ptd")))           % source kept
        end
    end
    
    %  Created with mlsystem.Newcl, inspired by Frank Gonzalez-Morphy's newfcn.
end
