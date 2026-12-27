classdef Test_E7Recon < matlab.unittest.TestCase
    %% Platform-independent tests of mlsiemens.E7ReconSpec and mlsiemens.E7Recon; synthetic
    %  fixtures and a fake launcher only.  No e7, JSRecon12 or listmode is touched.
    %
    %  Created 03-Dec-2026 by jjlee in repository mlsiemens/test/+mlsiemens_unittest.

    properties
        tmp
        lm_path
        ses_path
    end

    methods (Test)

        %% E7ReconSpec

        function test_sliding_window(this)
            s = mlsiemens.E7ReconSpec.sliding_window("fdg", window=10, stride=1, duration=300);
            this.verifyEqual(s.mode, "sliding")
            this.verifyEqual(s.starts, 0:9)
            this.verifyEqual(s.taus, 10*ones(1, 29))
            this.verifyEqual(s.tag, "-start")
            this.verifyEqual(s.duration, 299)
        end

        function test_sliding_window_stride_and_delay(this)
            s = mlsiemens.E7ReconSpec.sliding_window( ...
                "oo", window=20, stride=20, duration=80, time_delay=30);
            this.verifyEqual(s.starts, 30)
            this.verifyEqual(s.taus, 20*ones(1, 4))

            s = mlsiemens.E7ReconSpec.sliding_window("fdg", window=10, stride=5, duration=60);
            this.verifyEqual(s.starts, [0 5])
            this.verifyEqual(s.taus, 10*ones(1, 5))  % from start 5:  5-55 s
        end

        function test_contiguous(this)
            s = mlsiemens.E7ReconSpec.contiguous("co", [3 3 5]);
            this.verifyEqual(s.mode, "contiguous")
            this.verifyEqual(s.starts, 0)
            this.verifyEqual(s.tag, "-simple")
            [lmf, skip] = s.lmframes(0);
            this.verifyEqual(lmf, "0:3,3,5")
            this.verifyEqual(skip, 0)

            s = mlsiemens.E7ReconSpec.contiguous("co", [3 3 5], start=120);
            [lmf, skip] = s.lmframes(120);
            this.verifyEqual(lmf, "120:3,3,5")
            this.verifyEqual(skip, 120)
        end

        function test_static(this)
            s = mlsiemens.E7ReconSpec.static("fdg", 300);
            this.verifyEqual(s.taus, 300)
            this.verifyEqual(s.starts, 0)
            this.verifyEqual(s.tag, "-static")
        end

        function test_contiguous_rejects_many_starts(this)
            this.verifyError( ...
                @() mlsiemens.E7ReconSpec(mode="contiguous", taus=10, starts=[0 1]), ...
                "mlsiemens:ValueError")
        end

        function test_variant_tag(this)
            import mlsiemens.E7ReconSpec
            this.verifyEqual(E7ReconSpec.contiguous("fdg", 60).variant_tag, "")
            s = E7ReconSpec.contiguous("fdg", 60, iterations=8, psf=false);
            this.verifyEqual(s.variant_tag, "-i8-p0")
            this.verifyEqual(s.tag, "-i8-p0-simple")
            this.verifyEqual(s.lm_folder("lm", 0), "lm-i8-p0-simple0")
            s = E7ReconSpec.contiguous("fdg", 60, resolution=220, gaussian_fwhm=2.5, ...
                attenuation_correction=false, tof=false, fbp=true, absolute_scatter=false);
            this.verifyEqual(s.variant_tag, "-r220-fbp-t0-g2p5-nac-rel")
            s = E7ReconSpec.contiguous("fdg", 60, iterations=8, label="trial");
            this.verifyEqual(s.tag, "-trial-simple")
        end

        function test_sweep(this)
            base = mlsiemens.E7ReconSpec.sliding_window("fdg", window=10, stride=1, duration=60);
            specs = base.sweep(iterations=[2 4 8], psf=[false true]);
            this.verifyNumElements(specs, 6)
            this.verifyNumElements(unique([specs.tag]), 6)
            this.verifyEqual(sort([specs.iterations]), [2 2 4 4 8 8])
            this.verifyTrue(all([specs.mode] == "sliding"))
            this.verifyEqual(specs(1).starts, 0:9)
            this.verifyTrue(ismember("-start", [specs.tag]))  % iterations=4, psf=true are defaults
        end

        function test_bmc_params(this)
            s = mlsiemens.E7ReconSpec.contiguous("fdg", [10 10 20], start=5, ...
                iterations=8, subsets=3, psf=false, gaussian_fwhm=4, resolution=220);
            p = s.bmc_params(5, this.tmp);
            this.verifyClass(p, "mlsiemens.BrainMoCoParams2")
            this.verifyEqual(p.LMFrames, "5:10,10,20")
            this.verifyEqual(p.Skip, 5)
            this.verifyEqual(p.Iterations, 8)
            this.verifyEqual(p.Subsets, 3)
            this.verifyEqual(p.PSF, 0)
            this.verifyEqual(p.TOF, 1)
            this.verifyEqual(p.Gaussian, 4)
            this.verifyEqual(p.Resolution, 220)
            this.verifyEqual(p.NACFlag, 0)
            this.verifyEqual(p.doBMCDynamic, 1)

            fqfn = fullfile(this.tmp, "params.txt");
            p.writelines(fqfn);
            txt = readlines(fqfn);
            this.verifyTrue(any(txt == "Iterations" + sprintf("\t:=\t") + "8"))
            this.verifyTrue(any(txt == "PSF" + sprintf("\t:=\t") + "0"))
        end

        %% E7Recon

        function test_ctor_parses_bids(this)
            r = mlsiemens.E7Recon(this.lm_path);
            this.verifyEqual(r.sub, "sub-1")
            this.verifyEqual(r.ses, "ses-1")
            this.verifyEqual(r.project_folder, "PROJ")
            this.verifyEqual(r.home, this.tmp)
            this.verifyEqual(r.ses_path, this.ses_path)
        end

        function test_ctor_rejects_non_bids(this)
            this.verifyError(@() mlsiemens.E7Recon(this.tmp), "mlsiemens:ValueError")
        end

        function test_plan(this)
            r = mlsiemens.E7Recon(this.lm_path);
            base = mlsiemens.E7ReconSpec.sliding_window("fdg", window=10, stride=5, duration=60);
            T = r.plan(base.sweep(psf=[true false]));
            this.verifyEqual(height(T), 4)
            this.verifyEqual(T.lm_folder', ["lm-start0", "lm-start5", "lm-p0-start0", "lm-p0-start5"])
            this.verifyEqual(T.LMFrames(2), "5:10,10,10,10,10")
            this.verifyTrue(all(T.status == "planned"))
        end

        function test_dry_run_has_no_side_effects(this)
            r = mlsiemens.E7Recon(this.lm_path, dry_run=true, launcher=@(varargin) error("x:y", "called"));
            before = this.listing();
            T = r.run(mlsiemens.E7ReconSpec.static("fdg", 60));
            this.verifyEqual(T.status, "planned")
            this.verifyEqual(this.listing(), before)
        end

        function test_run_with_fake_launcher(this)
            r = mlsiemens.E7Recon(this.lm_path, ...
                launcher=@fake_launcher, n_workers=0, check_env=false, make_nifti=false);
            spec = mlsiemens.E7ReconSpec.sliding_window( ...
                "fdg", window=10, stride=5, duration=60, iterations=8);
            T = r.run(spec);

            this.verifyEqual(T.status', ["ok", "ok"])
            for f = ["lm-i8-start0", "lm-i8-start5"]
                % listmode folder duplicated per start
                this.verifyTrue(isfile(fullfile(this.ses_path, f, "fake.ptd")), f)
                % params written beside it, as pet<tag><start>/
                params = mglob(fullfile(this.ses_path, strrep(f, "lm", "pet"), "params_*.txt"));
                this.verifyNumElements(params, 1, f)
                this.verifyTrue(any(readlines(params) == "Iterations" + sprintf("\t:=\t") + "8"))
                % the launcher received (tagged lm folder, params file)
                args = readlines(fullfile(this.ses_path, f, "launched.txt"));
                this.verifyEqual(args(1), fullfile(this.ses_path, f))
                this.verifyEqual(args(2), params)
                % outputs moved from sub-*/+Output to the session
                this.verifyTrue(isfile(fullfile(this.ses_path, f + "-DynamicBMC", "a_000_000.v")), f)
            end
            this.verifyFalse(isfolder(fullfile(this.ses_path, "lm-start0")))
        end

        function test_run_reports_failures_and_continues(this)
            r = mlsiemens.E7Recon(this.lm_path, ...
                launcher=@flaky_launcher, n_workers=0, check_env=false, make_nifti=false);
            specs = [ ...
                mlsiemens.E7ReconSpec.static("fdg", 60, label="throws"), ...
                mlsiemens.E7ReconSpec.static("fdg", 60, label="silent"), ...
                mlsiemens.E7ReconSpec.static("fdg", 60, label="fine")];
            T = r.run(specs);
            this.verifyEqual(T.status', ["failed", "no_output", "ok"])
            this.verifySubstring(T.message(1), "boom")
        end

        function test_run_restores_listmode_removed_by_clean(this)
            % build_clean() leaves lm-* folders without listmode; a rerun must copy it again
            mkdir(fullfile(this.ses_path, "lm-static0"));
            r = mlsiemens.E7Recon(this.lm_path, ...
                launcher=@fake_launcher, n_workers=0, check_env=false, make_nifti=false);
            T = r.run(mlsiemens.E7ReconSpec.static("fdg", 60));
            this.verifyEqual(T.status, "ok")
            this.verifyTrue(isfile(fullfile(this.ses_path, "lm-static0", "fake.ptd")))
        end
    end

    methods (TestMethodSetup)
        function setupTest(this)
            for v = ["PROJECT_FOLDER", "SINGULARITY_HOME"]
                v0 = getenv(v);
                this.addTeardown(@() setenv(v, v0))
            end
            this.tmp = string(tempname);
            this.ses_path = fullfile(this.tmp, "PROJ", "sourcedata", "sub-1", "ses-1");
            this.lm_path = fullfile(this.ses_path, "lm");
            mkdir(this.lm_path);
            writelines("not listmode", fullfile(this.lm_path, "fake.ptd"));
            this.addTeardown(@() rmdir(this.tmp, "s"))
        end
    end

    methods (Access = private)
        function l = listing(this)
            d = dir(fullfile(this.tmp, "**", "*"));
            l = sort(string(fullfile({d.folder}, {d.name})));
        end
    end
end

function [s, r] = fake_launcher(data_folder, params_file)
    %% stands in for cscript BMC.js:  records its arguments, writes an image to sub-*/+Output
    s = 0;
    r = "fake";
    writelines([string(data_folder); string(params_file)], fullfile(data_folder, "launched.txt"));
    [ses_path, lm_folder] = fileparts(data_folder);
    out = fullfile(fileparts(ses_path), "+Output", lm_folder + "-DynamicBMC");
    mkdir(out);
    writelines("x", fullfile(out, "a_000_000.v"));
end

function [s, r] = flaky_launcher(data_folder, params_file)
    if contains(data_folder, "throws")
        error("mlsiemens:RuntimeError", "boom")
    end
    if contains(data_folder, "silent")
        s = 0;
        r = "";
        return
    end
    [s, r] = fake_launcher(data_folder, params_file);
end
