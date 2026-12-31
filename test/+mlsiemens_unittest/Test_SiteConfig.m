classdef Test_SiteConfig < matlab.unittest.TestCase
    %% Platform-independent tests of mlsiemens.SiteConfig, on a made-up configuration folder.

    properties
        tmp
    end

    methods (TestMethodSetup)
        function make_folder(this)
            this.tmp = string(tempname);
            mkdir(this.tmp);
            this.addTeardown(@() rmdir(this.tmp, "s"))
            env0 = getenv(mlsiemens.SiteConfig.ENV);
            this.addTeardown(@() setenv(mlsiemens.SiteConfig.ENV, env0))
            setenv(mlsiemens.SiteConfig.ENV, this.tmp);
        end
    end

    methods (Test)
        function test_folder_follows_env(this)
            this.verifyEqual(mlsiemens.SiteConfig.folder(), this.tmp)
            setenv(mlsiemens.SiteConfig.ENV, "");
            this.verifyTrue(endsWith(mlsiemens.SiteConfig.folder(), ".mlsiemens"))
        end

        function test_absent_file_is_an_error_not_empty(this)
            this.verifyFalse(mlsiemens.SiteConfig.has("examples.csv"))
            this.verifyError(@() mlsiemens.SiteConfig.file("examples.csv"), "mlsiemens:SiteConfigNotFound")
            this.verifyError(@() mlsiemens.SiteConfig.id("sub_01"), "mlsiemens:SiteConfigNotFound")
            this.verifyError(@() mlsiemens.SiteConfig.ids("subs_a"), "mlsiemens:SiteConfigNotFound")
        end

        function test_id_and_ids(this)
            writelines(["key,value", "sub_01,000001", "ses_01,20000102030405", ...
                "subs_a,000001;000002;000003", "lm_file_01,000001.PT.Example_(Adult).602.PET_LISTMODE.x.ptd", ...
                "blank,", "twice,a", "twice,b"], fullfile(this.tmp, "examples.csv"));
            this.verifyTrue(mlsiemens.SiteConfig.has("examples.csv"))
            this.verifyEqual(mlsiemens.SiteConfig.id("sub_01"), "000001")       % leading zeros kept
            this.verifyEqual(mlsiemens.SiteConfig.id("ses_01"), "20000102030405")
            this.verifyEqual(mlsiemens.SiteConfig.ids("subs_a"), ["000001", "000002", "000003"])
            this.verifyEqual(mlsiemens.SiteConfig.ids("sub_01"), "000001")
            this.verifyEqual(mlsiemens.SiteConfig.id("lm_file_01"), "000001.PT.Example_(Adult).602.PET_LISTMODE.x.ptd")
            this.verifyError(@() mlsiemens.SiteConfig.id("absent"), "mlsiemens:SiteConfigKeyNotFound")
            this.verifyError(@() mlsiemens.SiteConfig.id("blank"), "mlsiemens:SiteConfigKeyNotFound")
            this.verifyError(@() mlsiemens.SiteConfig.id("twice"), "mlsiemens:SiteConfigKeyNotFound")
        end
    end
end
