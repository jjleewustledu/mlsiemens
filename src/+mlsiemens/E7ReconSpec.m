classdef E7ReconSpec
    %% Describes one e7 reconstruction of a listmode:  its framing and its algorithm.
    %  A value object without side effects; mlsiemens.E7Recon executes it.
    %
    %  Framing.  e7 is run once per element of starts, each run reconstructing the contiguous
    %  frames taus (s) beginning at that start (s from the listmode's start).
    %      contiguous:  one start; frames abut.            E7ReconSpec.contiguous(), static()
    %      sliding:     many starts; frames overlap, so that windows of taus(1) s slide by the
    %                   stride between starts.              E7ReconSpec.sliding_window()
    %
    %  Algorithm.  Defaults are the Vision defaults of BrainMoCoParams2:  OP-OSEM, 4 iterations,
    %  5 subsets, PSF, TOF, 440 x 440, no postfilter, absolute scatter, attenuation corrected.
    %  Any departure is recorded in variant_tag, which names the working folders and products,
    %  so that variants of one listmode never overwrite each other.  See sweep().
    %
    %  Examples:
    %      import mlsiemens.E7ReconSpec
    %      s = E7ReconSpec.sliding_window("fdg", window=10, stride=1, duration=300);
    %      s = E7ReconSpec.contiguous("co", [3*ones(1,20) 5*ones(1,48)]);
    %      s = E7ReconSpec.static("fdg", 300, psf=false, gaussian_fwhm=4);
    %      specs = s.sweep(iterations=[2 4 8 12], psf=[true false]);
    %
    %  Created 03-Dec-2026 by jjlee in repository mlsiemens/src/+mlsiemens.

    properties
        tracer (1,1) string = "unknown"  % as known to mlpet.Radionuclides, e.g., "fdg", "oo", "co", "ho"
        mode (1,1) string {mustBeMember(mode, ["contiguous", "sliding"])} = "contiguous"
        taus (1,:) double {mustBeInteger, mustBePositive} = 120       % frame durations, s
        starts (1,:) double {mustBeInteger, mustBeNonnegative} = 0    % s from listmode start; one e7 run each
        model (1,1) string = "Vision"

        resolution (1,1) double {mustBeInteger, mustBePositive} = 440 % transaxial matrix; Vision 220 | 440
        fbp (1,1) logical = false                                     % FBP instead of OP-OSEM
        iterations (1,1) double {mustBeInteger, mustBePositive} = 4
        subsets (1,1) double {mustBeInteger, mustBePositive} = 5      % e7 enforces 5 for Vision
        psf (1,1) logical = true                                      % point-spread function modelling
        tof (1,1) logical = true                                      % time of flight
        gaussian_fwhm (1,1) double {mustBeNonnegative} = 0            % mm, isotropic postfilter; 0 for none
        hanning_fwhm (1,1) double {mustBeNonnegative} = 0             % mm; ignored by e7 if gaussian_fwhm > 0
        zoom (1,1) double {mustBeMember(zoom, [1 2])} = 2
        attenuation_correction (1,1) logical = true
        absolute_scatter (1,1) logical = true                         % false for relative scatter scaling

        base_tag (1,1) string = ""  % "" selects "-simple" (contiguous) or "-start" (sliding)
        label (1,1) string = ""     % replaces the generated variant_tag, e.g., "trial" -> "-trial"
    end

    properties (Dependent)
        duration     % s of listmode needed, from the listmode's start
        tag          % variant_tag + base tag; working folders are <lm folder><tag><start>
        variant_tag  % "" for default algorithm, else, e.g., "-i8-p0"
    end

    methods %% GET
        function g = get.duration(this)
            g = max(this.starts) + sum(this.taus);
        end
        function g = get.tag(this)
            base = this.base_tag;
            if base == ""
                if this.mode == "sliding"
                    base = "-start";
                else
                    base = "-simple";
                end
            end
            g = this.variant_tag + this.dashed(base);
        end
        function g = get.variant_tag(this)
            if this.label ~= ""
                g = this.dashed(this.label);
                return
            end
            d = mlsiemens.E7ReconSpec();
            g = "";
            if this.resolution ~= d.resolution; g = g + "-r" + this.resolution; end
            if this.fbp; g = g + "-fbp"; end
            if this.iterations ~= d.iterations; g = g + "-i" + this.iterations; end
            if this.subsets ~= d.subsets; g = g + "-s" + this.subsets; end
            if this.psf ~= d.psf; g = g + "-p" + double(this.psf); end
            if this.tof ~= d.tof; g = g + "-t" + double(this.tof); end
            if this.gaussian_fwhm > 0; g = g + "-g" + this.num2tag(this.gaussian_fwhm); end
            if this.hanning_fwhm > 0; g = g + "-h" + this.num2tag(this.hanning_fwhm); end
            if this.zoom ~= d.zoom; g = g + "-z" + this.zoom; end
            if ~this.attenuation_correction; g = g + "-nac"; end
            if ~this.absolute_scatter; g = g + "-rel"; end
        end
    end

    methods
        function this = E7ReconSpec(opts)
            %% Name-value arguments are this class' properties, e.g.,
            %  E7ReconSpec(tracer="fdg", mode="sliding", taus=10*ones(1,29), starts=0:9, psf=false).
            %  The factories contiguous(), sliding_window() and static() are more convenient.

            arguments
                opts.?mlsiemens.E7ReconSpec
            end
            fields = string(fieldnames(opts));
            for fi = 1:numel(fields)
                this.(fields(fi)) = opts.(fields(fi));
            end
            this.validate();
        end

        function p = bmc_params(this, start, filepath)
            %% the parameters of BMC.js for the e7 run beginning at start.
            %  Args:
            %      start (1,1) double:  s; an element of this.starts.
            %      filepath {mustBeFolder}:  where p.writelines() will write the parameter file.
            %  Returns:
            %      p mlsiemens.BrainMoCoParams2

            arguments
                this mlsiemens.E7ReconSpec
                start (1,1) double {mustBeInteger, mustBeNonnegative}
                filepath {mustBeFolder}
            end
            [lmf, skip] = this.lmframes(start);
            p = mlsiemens.BrainMoCoParams2( ...
                Skip=skip, ...
                LMFrames=lmf, ...
                model=this.model, ...
                tracer=this.tracer, ...
                filepath=filepath, ...
                is_dyn=true, ...
                res=this.resolution, ...
                fbp=double(this.fbp), ...
                psf=double(this.psf), ...
                tof=double(this.tof), ...
                iter=this.iterations, ...
                nac_flag=double(~this.attenuation_correction), ...
                abs_flag=double(this.absolute_scatter));
            p.Subsets = this.subsets;
            p.Gaussian = this.gaussian_fwhm;
            p.Hanning = this.hanning_fwhm;
            p.Zoom = this.zoom;
        end

        function f = lm_folder(this, lm_prefix, start)
            %% name of the working copy of the listmode folder lm_prefix for the run at start,
            %  e.g., "lm-start3", "lm-i8-p0-simple0"; e7 names its outputs after it.

            arguments
                this mlsiemens.E7ReconSpec
                lm_prefix (1,1) string
                start (1,1) double
            end
            f = lm_prefix + this.tag + start;
        end

        function [lmf, skip] = lmframes(this, start)
            %% LMFrames, "start:tau,tau,...", and Skip (s) of JSRecon12 for the run at start

            arguments
                this mlsiemens.E7ReconSpec
                start (1,1) double {mustBeInteger, mustBeNonnegative}
            end
            [lmf, skip] = mlsiemens.BrainMoCo2.mat2lmframes(this.taus, start=start);
        end

        function specs = sweep(this, varargin)
            %% variants of this over the Cartesian product of the listed property values, e.g.,
            %  specs = s.sweep(iterations=[2 4 8], psf=[true false]);  % 1 x 6
            %  The first-named property varies slowest.  Each variant has its own tag.

            names = string(varargin(1:2:end));
            values = varargin(2:2:end);
            assert(numel(names) == numel(values), "mlsiemens:ValueError", ...
                "%s: requires name-value pairs", stackstr())
            specs = this;
            for ni = 1:numel(names)
                vals = values{ni};
                if ischar(vals); vals = string(vals); end
                next = repmat(this, 1, 0);
                for s = specs
                    for vi = 1:numel(vals)
                        s1 = s;
                        s1.(names(ni)) = vals(vi);
                        next(end+1) = s1; %#ok<AGROW>
                    end
                end
                specs = next;
            end
            for s = specs
                s.validate();
            end
            tags = [specs.tag];
            assert(numel(unique(tags)) == numel(tags), "mlsiemens:ValueError", ...
                "%s: variants share tags, and would overwrite each other: %s", ...
                stackstr(), join(tags, " "))
        end

        function validate(this)
            %% throws mlsiemens:ValueError for an inconsistent specification

            if this.mode == "contiguous" && ~isscalar(this.starts)
                error("mlsiemens:ValueError", ...
                    "%s: contiguous framing has one start; received %i", stackstr(), numel(this.starts))
            end
            if isempty(this.starts) || isempty(this.taus)
                error("mlsiemens:ValueError", "%s: starts and taus may not be empty", stackstr())
            end
            if numel(unique(this.starts)) < numel(this.starts)
                error("mlsiemens:ValueError", "%s: starts repeat", stackstr())
            end
        end
    end

    methods (Static)
        function this = contiguous(tracer, taus, opts)
            %% frames taus (s) abutting from opts.start (s).
            %  E7ReconSpec.contiguous("fdg", [3*ones(1,23) 5*ones(1,6) 10*ones(1,8) 30*ones(1,4)])
            %  Further name-value arguments are properties, e.g., iterations=8, psf=false.

            arguments
                tracer (1,1) string
                taus (1,:) double
                opts.?mlsiemens.E7ReconSpec
                opts.start (1,1) double = 0
            end
            opts.starts = opts.start;
            opts = rmfield(opts, "start");
            opts.tracer = tracer;
            opts.taus = taus;
            opts.mode = "contiguous";
            copts = namedargs2cell(opts);
            this = mlsiemens.E7ReconSpec(copts{:});
        end

        function this = sliding_window(tracer, opts)
            %% windows of opts.window s sliding by opts.stride s, over opts.duration s that
            %  begin opts.time_delay s after the listmode's start.  e7 is run from each of
            %  starts = time_delay + (0:stride:window-1), each run reconstructing as many
            %  abutting windows as fit in the duration.
            %  E7ReconSpec.sliding_window("fdg", window=10, stride=1, duration=300)
            %      -> starts 0:9, taus 10*ones(1,29); as BrainMoCo2.create_fdg_phantom
            %  Further name-value arguments are properties, e.g., iterations=8, psf=false.

            arguments
                tracer (1,1) string
                opts.?mlsiemens.E7ReconSpec
                opts.window (1,1) double {mustBeInteger, mustBePositive} = 10
                opts.stride (1,1) double {mustBeInteger, mustBePositive} = 1
                opts.duration (1,1) double {mustBeInteger, mustBePositive}
                opts.time_delay (1,1) double {mustBeInteger, mustBeNonnegative} = 0
            end
            if ~isfield(opts, "duration")
                error("mlsiemens:ValueError", "%s: requires duration=<s>", stackstr())
            end
            offsets = 0:opts.stride:(opts.window - 1);
            n = floor((opts.duration - offsets(end))/opts.window);
            if n < 1
                error("mlsiemens:ValueError", ...
                    "%s: duration %g s holds no window of %g s from offset %g s", ...
                    stackstr(), opts.duration, opts.window, offsets(end))
            end
            opts.starts = opts.time_delay + offsets;
            opts.taus = opts.window*ones(1, n);
            opts = rmfield(opts, ["window", "stride", "duration", "time_delay"]);
            opts.tracer = tracer;
            opts.mode = "sliding";
            copts = namedargs2cell(opts);
            this = mlsiemens.E7ReconSpec(copts{:});
        end

        function this = static(tracer, tau, opts)
            %% a single frame of tau s from opts.start s; tagged "-static".
            %  E7ReconSpec.static("fdg", 300)

            arguments
                tracer (1,1) string
                tau (1,1) double
                opts.?mlsiemens.E7ReconSpec
                opts.start (1,1) double = 0
            end
            if ~isfield(opts, "base_tag")
                opts.base_tag = "-static";
            end
            copts = namedargs2cell(opts);
            this = mlsiemens.E7ReconSpec.contiguous(tracer, tau, copts{:});
        end
    end

    methods (Static, Access = private)
        function s = dashed(s)
            if ~startsWith(s, "-")
                s = "-" + s;
            end
        end
        function t = num2tag(x)
            t = strrep(string(x), ".", "p");
        end
    end
end
