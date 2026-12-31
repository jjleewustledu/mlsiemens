classdef Test_BrainMoCoBuilder < matlab.unittest.TestCase
    %% Platform-independent tests of mlsiemens.BrainMoCoBuilder's cross-calibration manifest.
    %  Staging itself runs on vglab2 (Test_JSReconBuilder_Win.test_BMCBuilder_build_crosscal*).
    %
    %  Created 01-Nov-2026 by jjlee in repository /Users/jjlee/MATLAB-Drive/mlsiemens/test/+mlsiemens_unittest.

    methods (Test)
        function test_read_crosscal_manifest(this)
            % the reader and the table's columns, on the made-up rows tracked with the code
            T = mlsiemens.BrainMoCoBuilder.read_crosscal_manifest(this.example_manifest());
            this.verifyEqual(T.sub', ["000001", "000002", "000003"])
            this.verifyTrue(all(ismember(T.status, ["ready", "staged", "blocked_no_ct", "blocked_no_lm"])))

            r = T(T.sub == "000001", :);
            this.verifyEqual(r.status, "staged")
            this.verifyEqual(r.ct_series, "2")
            this.verifyEqual(r.series_pet{1}, ["2", "3"])
            this.verifyEqual(r.ses, "20000102030405")

            r = T(T.sub == "000002", :);
            this.verifyEqual(r.ct_series, "15")
            this.verifyEqual(r.series_pet{1}, ["15", "16", "17", "18"])

            % rows that can be staged must name listmode, DICOM and CT, and convert the CT series
            ok = ismember(T.status, ["ready", "staged"]);
            this.verifyTrue(any(ok))
            for ri = find(ok)'
                this.verifyTrue(ismember(T.ct_series(ri), T.series_pet{ri}), T.sub(ri))
            end
            this.verifyTrue(all(strlength(T.lm_folder(ok)) > 0 & strlength(T.dcm_folder(ok)) > 0 & ...
                strlength(T.ct_series(ok)) > 0))
        end

        function test_site_manifest_is_valid(this)
            % the same checks on the site's own table; filtered, not passed, where there is none
            this.assumeTrue(mlsiemens.SiteConfig.has("crosscal_phantoms.csv"), ...
                "no crosscal_phantoms.csv in the site configuration " + mlsiemens.SiteConfig.folder())
            T = mlsiemens.BrainMoCoBuilder.read_crosscal_manifest();
            this.verifyNotEmpty(T)
            this.verifyTrue(all(ismember(T.status, ["ready", "staged", "blocked_no_ct", "blocked_no_lm"])))
            ok = ismember(T.status, ["ready", "staged"]);
            for ri = find(ok)'
                this.verifyTrue(ismember(T.ct_series(ri), T.series_pet{ri}), "row " + ri)
            end
            this.verifyTrue(all(strlength(T.lm_folder(ok)) > 0 & strlength(T.dcm_folder(ok)) > 0 & ...
                strlength(T.ct_series(ok)) > 0))
        end

        function test_manifest_absent_fails_loudly(this)
            % no table in the site configuration is an error that names it, never an empty table
            tmp = string(tempname);
            mkdir(tmp);
            this.addTeardown(@() rmdir(tmp, "s"))
            env0 = getenv(mlsiemens.SiteConfig.ENV);
            this.addTeardown(@() setenv(mlsiemens.SiteConfig.ENV, env0))
            setenv(mlsiemens.SiteConfig.ENV, tmp);
            this.verifyError(@() mlsiemens.BrainMoCoBuilder.read_crosscal_manifest(), ...
                "mlsiemens:SiteConfigNotFound")
            this.verifyError(@() mlsiemens.BrainMoCoBuilder.stage_crosscal_phantoms(), ...
                "mlsiemens:SiteConfigNotFound")
            this.verifyError(@() mlsiemens.BrainMoCoBuilder.read_crosscal_manifest(fullfile(tmp, "none.csv")), ...
                "mlsiemens:FileNotFoundError")
        end

        function test_stage_skips_blocked_rows(this)
            % blocked rows are reported as skipped with their reason, and nothing is staged
            T = mlsiemens.BrainMoCoBuilder.read_crosscal_manifest(this.example_manifest());
            blocked = T(startsWith(T.status, "blocked"), :);
            this.assertNotEmpty(blocked, "the example manifest must keep a blocked row")
            report = mlsiemens.BrainMoCoBuilder.stage_crosscal_phantoms( ...
                manifest=this.example_manifest(), subs=blocked.sub');
            this.verifyEqual(sort(report.sub), sort(blocked.sub))
            this.verifyTrue(all(report.outcome == "skipped"))
            for si = 1:height(blocked)
                this.verifyEqual(report.detail(report.sub == blocked.sub(si)), blocked.status(si))
            end
        end

        function test_find_ct_explicit_ac_series(this)
            % a phantom session with an AC CT (500-mm FOV, series 2) and a display CT (300 mm, 3)
            tmp = string(tempname);
            this.addTeardown(@() rmdir(tmp, "s"))
            pet = fullfile(tmp, "sub-1", "dcm", "pet");
            mkdir(pet);
            names = ["sub-1_ses-20000102032224_AC_CT_Brain_3.0_Hr38-2", ...
                     "sub-1_ses-20000102032224_CT_Brain_3.0_Hr38_1-3"];
            for n = names
                writelines("x", fullfile(pet, n + ".nii.gz"));
                writelines(jsonencode(struct("dicom_folder", "/dcm/" + n)), fullfile(pet, n + ".json"));
            end
            bmcb = mlsiemens.BrainMoCoBuilder(raw_lm_path=fullfile(tmp, "sub-1", "lm"));
            dt = datetime(2000, 1, 2, 3, 24, 57, TimeZone="local");

            this.verifyEqual(string(bmcb.find_ct(dt=dt)), "/dcm/" + names(2))               % default: display CT
            this.verifyEqual(string(bmcb.find_ct(dt=dt, ct_series=2)), "/dcm/" + names(1))  % explicit AC CT
            this.verifyEqual(string(bmcb.find_ct(dt=dt, ct_series=3)), "/dcm/" + names(2))
            this.verifyError(@() bmcb.find_ct(dt=dt, ct_series=7), "mlsiemens:FileNotFoundError")
        end

        function test_symlink_staging_refuses_silent_relink(this)
            % re-staging may not re-point lm/CT (the mu-map CT) or listmode links unless relink=true
            tmp = string(tempname);
            this.addTeardown(@() rmdir(tmp, "s"))
            env0 = {getenv("SINGULARITY_HOME"), getenv("PROJECT_FOLDER")};
            this.addTeardown(@() setenv("SINGULARITY_HOME", env0{1}))
            this.addTeardown(@() setenv("PROJECT_FOLDER", env0{2}))
            setenv("SINGULARITY_HOME", tmp); setenv("PROJECT_FOLDER", "P");
            mkdir(fullfile(tmp, "src", "ct3")); mkdir(fullfile(tmp, "src", "ct2"));
            writelines("n", fullfile(tmp, "src", "x.PET_CALIBRATION.ptd"));
            writelines("l", fullfile(tmp, "src", "x.PET_LISTMODE.ptd"));
            bmcb = mlsiemens.BrainMoCoBuilder(raw_lm_path=fullfile(tmp, "raw", "sub-1", "lm"));
            s = struct("datetimestr", "20000102032457", "ct", fullfile(tmp, "src", "ct3"), ...
                "norm", fullfile(tmp, "src", "x.PET_CALIBRATION.ptd"), "ptd", fullfile(tmp, "src", "x.PET_LISTMODE.ptd"));
            ct_link = fullfile(tmp, "P", "sourcedata", "sub-1", "ses-20000102032457", "lm", "CT");

            bmcb.build_sourcedata_lm(s, do_symlink=true);
            bmcb.build_sourcedata_lm(s, do_symlink=true);  % same targets: idempotent
            [~, r] = system("readlink '" + ct_link + "'");
            this.verifyEqual(strtrim(string(r)), string(s.ct))

            s2 = s; s2.ct = fullfile(tmp, "src", "ct2");
            this.verifyError(@() bmcb.build_sourcedata_lm(s2, do_symlink=true), "mlsiemens:StagingError")
            [~, r] = system("readlink '" + ct_link + "'");
            this.verifyEqual(strtrim(string(r)), string(s.ct))  % unchanged after refusal

            bmcb.build_sourcedata_lm(s2, do_symlink=true, relink=true);
            [~, r] = system("readlink '" + ct_link + "'");
            this.verifyEqual(strtrim(string(r)), string(s2.ct))
        end

        function test_stage_unknown_sub_fails_loudly(this)
            this.verifyError(@() mlsiemens.BrainMoCoBuilder.stage_crosscal_phantoms( ...
                manifest=this.example_manifest(), subs="999999"), "mlsiemens:ValueError")
        end
    end

    methods (Static)
        function fqfn = example_manifest()
            %% data/crosscal_phantoms.example.csv, made-up rows with the real table's columns
            fqfn = fullfile(fileparts(fileparts(fileparts(mfilename("fullpath")))), ...
                "data", "crosscal_phantoms.example.csv");
            assert(isfile(fqfn), "missing %s", fqfn)
        end
    end
end
