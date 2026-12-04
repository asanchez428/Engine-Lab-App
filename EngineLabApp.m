classdef EngineLabApp < handle
%ENGINELABAPP  Virtual Thermodynamics Lab - build, test and tune a 5.7 L V8.
%   >> app = EngineLabApp;
%
%   The left panel is YOUR ENGINE (five sliders and three upgrades). The tabs
%   are different ways to play with it:
%     Workshop  - watch the cycle in 2D or 3D, step through it, hover the graphs
%     Missions  - five engineering goals with live pass/fail and stars
%     Arena     - optimise for power, economy or survival and beat the stock tune
%     Dyno Room - rpm sweeps, build comparison and a 3D tuning map
%     Guide     - quick instructions and data sources
%   Progress is NOT saved: everything starts fresh each time the app opens.
%   All thermodynamics lives in engine_model.m / engine_score.m / engine_sweep.m / engine_map.m.

    properties
        Fig
        Tabs
        P                           % current parameter struct
        R                           % current results
        S                           % current score
        Mode = 'free'               % 'free' | 'mission' | 'arena' | 'dyno'
        PrevVals = []
        PrevM = []
        LastTouched = ''
        Phase = 0                   % animation crank angle [deg]
        Frame = 1
        Playing = false
        Tmr = []
        LastTick = uint64(0)
        LastStage = ""
        ViewMode = '2d'             % '2d' | '3d' | 'v8'
        Built = struct('v2',false,'v3',false,'v8',false)
        G = struct()                % 2D animation handles + cursors
        H3 = struct()               % 3D cylinder handles
        HV = struct()               % 3D V8 handles
        SL = struct()               % sliders
        LB = struct()               % slider labels
        CB = struct()               % upgrade checkboxes
        axScore
        lblFlags
        lblStatus
        % workshop
        gStage
        gTheta
        gP
        gT
        gM
        btnView
        pnl2
        pnl3
        pnlV
        axCyl
        axCyl3
        axEng
        btnPlay
        slSlow
        lblSlow
        slScrub
        lblScrub
        txtNarr
        txtCoach
        axPV
        axP
        axT
        axM
        axFlow
        axEn
        txtSheet
        % missions
        lbMission
        txtBrief
        tblMission
        lblStars
        lblHint
        btnSubmit
        axTrophy
        Stars = [0 0 0 0 0]
        MissionStars = 0
        % arena
        ddObj
        txtLocks
        gaugeArena
        axArena
        txtTips
        tblBoard
        lblBest
        lblStock
        Board = []
        Stock = struct()
        % dyno
        ddDyno
        pnlDyno
        pnlMap
        axDyno
        axMap
        btnMap
        lblMap
        tblDyno
        Dyno = struct('stock',[],'cur',[],'pin',[])
        MapData = []
    end

    % =====================================================================
    methods
        function app = EngineLabApp()
            delete(timerfindall('Tag','EngineLabAnim'));        % leftovers from a crashed session
            try      % older versions saved progress to a file: remove it so every launch starts fresh
                f = fullfile(fileparts(mfilename('fullpath')), 'engine_lab_progress.mat');
                if exist(f, 'file'), delete(f); end
            catch
            end
            app.P = engine_defaults();
            app.buildUI();
            app.runModel();
        end

        function delete(app)
            app.stopAnim();
        end

        % ==================================================== UI building
        function buildUI(app)
            app.Fig = uifigure('Name','Virtual Thermodynamics Lab - 5.7 L V8 Engine Builder', ...
                'Position',[30 30 1560 920],'Color',[0.96 0.96 0.97]);
            app.Fig.CloseRequestFcn = @(~,~) app.onClose();
            root = uigridlayout(app.Fig,[1 2]);
            root.ColumnWidth = {320,'1x'};  root.Padding = [6 6 6 6];
            app.buildBuildPanel(root);
            app.Tabs = uitabgroup(root);
            app.Tabs.Layout.Column = 2;
            app.Tabs.SelectionChangedFcn = @(~,e) app.onTab(e);
            app.buildWorkshop(uitab(app.Tabs,'Title','Workshop'));
            app.buildMissions(uitab(app.Tabs,'Title','Missions'));
            app.buildArena(uitab(app.Tabs,'Title','Challenge Arena'));
            app.buildDyno(uitab(app.Tabs,'Title','Dyno Room'));
            app.buildGuide(uitab(app.Tabs,'Title','Guide'));
        end

        function buildBuildPanel(app, root)
            pnl = uipanel(root,'Title','YOUR ENGINE','FontWeight','bold');
            pnl.Layout.Column = 1;
            specs = ctrlSpec();  tg = togSpec();
            rh = {26};
            for i = 1:numel(specs), rh = [rh, {18, 40}]; end %#ok<AGROW>
            for i = 1:numel(tg),    rh = [rh, {24}];     end %#ok<AGROW>
            rh = [rh, {34, 170, 52, '1x'}];
            g = uigridlayout(pnl, [numel(rh) 1]);
            g.RowHeight = rh;  g.Padding = [8 6 8 6];  g.RowSpacing = 2;

            t = uilabel(g,'Text','5.7 L V8 (350 cu in) | 4.00 x 3.48 in','FontWeight','bold','FontColor',[0.15 0.25 0.5]);
            t.Layout.Row = 1;
            for i = 1:numel(specs)
                app.makeSlider(g, 2 + 2*(i-1), specs(i));
            end
            row = 2 + 2*numel(specs);
            for i = 1:numel(tg)
                nm = tg(i).name;
                cb = uicheckbox(g,'Text',tg(i).label,'Value',false,'ValueChangedFcn',@(~,~) app.onToggle(nm));
                cb.Layout.Row = row + i - 1;
                try, cb.Tooltip = ctrlHelp(nm).what; catch, end
                app.CB.(nm) = cb;
            end
            row = row + numel(tg);
            b = uibutton(g,'Text','Reset to stock','ButtonPushedFcn',@(~,~) app.onReset());
            b.Layout.Row = row;
            app.axScore = uiaxes(g);  app.axScore.Layout.Row = row + 1;
            styleAxes(app.axScore);
            app.lblFlags = uilabel(g,'Text','','WordWrap','on','FontWeight','bold','VerticalAlignment','top');
            app.lblFlags.Layout.Row = row + 2;
            app.lblStatus = uilabel(g,'Text','Ready','WordWrap','on','VerticalAlignment','top','FontColor',[0.4 0.4 0.4]);
            app.lblStatus.Layout.Row = row + 3;
        end

        function makeSlider(app, g, row, spec)
            nm = spec.name;
            lbl = uilabel(g,'Text',ctrlLabel(nm, spec.default),'FontWeight','bold');
            lbl.Layout.Row = row;
            sl = uislider(g,'Limits',spec.lims,'Value',spec.default);
            sl.Layout.Row = row + 1;
            sl.MajorTicks = spec.lims;
            sl.MajorTickLabels = {sprintf('%g',spec.lims(1)), sprintf('%g',spec.lims(2))};
            sl.MinorTicks = [];
            sl.ValueChangingFcn = @(~,e) app.onSliding(nm, e.Value);
            sl.ValueChangedFcn  = @(~,~) app.onSlid(nm);
            try, sl.Tooltip = ctrlHelp(nm).what; catch, end
            app.LB.(nm) = lbl;  app.SL.(nm) = sl;
        end

        % ------------------------------------------------------- Workshop
        function buildWorkshop(app, tab)
            fg = uigridlayout(tab,[1 2]);
            fg.ColumnWidth = {'0.95x','1.25x'};  fg.Padding = [4 4 4 4];

            lg = uigridlayout(fg,[8 1]);  lg.Layout.Column = 1;
            lg.Padding = [0 0 0 0];  lg.RowSpacing = 3;
            lg.RowHeight = {46,30,'1x',34,30,30,60,104};

            gg = uigridlayout(lg,[1 5]);  gg.Layout.Row = 1;
            gg.Padding = [0 0 0 0];  gg.ColumnSpacing = 4;
            app.gStage = make_gauge(gg);  app.gTheta = make_gauge(gg);  app.gP = make_gauge(gg);
            app.gT = make_gauge(gg);      app.gM = make_gauge(gg);

            vg = uigridlayout(lg,[1 3]);  vg.Layout.Row = 2;  vg.Padding = [0 0 0 0];
            b1 = uibutton(vg,'Text','2D cutaway','ButtonPushedFcn',@(~,~) app.onView('2d'));
            b2 = uibutton(vg,'Text','3D cylinder','ButtonPushedFcn',@(~,~) app.onView('3d'));
            b3 = uibutton(vg,'Text','3D V8 engine','ButtonPushedFcn',@(~,~) app.onView('v8'));
            app.btnView = [b1 b2 b3];

            app.pnl2 = uipanel(lg,'BorderType','none');  app.pnl2.Layout.Row = 3;
            app.pnl3 = uipanel(lg,'BorderType','none');  app.pnl3.Layout.Row = 3;
            app.pnlV = uipanel(lg,'BorderType','none');  app.pnlV.Layout.Row = 3;
            g2 = uigridlayout(app.pnl2,[1 1]);  g2.Padding = [0 0 0 0];  app.axCyl  = uiaxes(g2);
            g3 = uigridlayout(app.pnl3,[1 1]);  g3.Padding = [0 0 0 0];  app.axCyl3 = uiaxes(g3);
            gV = uigridlayout(app.pnlV,[1 1]);  gV.Padding = [0 0 0 0];  app.axEng  = uiaxes(gV);
            styleAxes(app.axCyl);  styleAxes(app.axCyl3);  styleAxes(app.axEng);
            app.pnl3.Visible = 'off';  app.pnlV.Visible = 'off';

            tg = uigridlayout(lg,[1 5]);  tg.Layout.Row = 4;  tg.Padding = [0 0 0 0];
            tg.ColumnWidth = {'1x','1x','1.5x','1x','1x'};
            uibutton(tg,'Text','|<','ButtonPushedFcn',@(~,~) app.jumpEvent(-1),'Tooltip','Previous key event');
            uibutton(tg,'Text','<','ButtonPushedFcn',@(~,~) app.stepBy(-1),'Tooltip','Step back 5 deg');
            app.btnPlay = uibutton(tg,'Text','Play','ButtonPushedFcn',@(~,~) app.onPlay(), ...
                'FontWeight','bold','BackgroundColor',[0.2 0.55 0.3],'FontColor','w');
            uibutton(tg,'Text','>','ButtonPushedFcn',@(~,~) app.stepBy(1),'Tooltip','Step forward 5 deg');
            uibutton(tg,'Text','>|','ButtonPushedFcn',@(~,~) app.jumpEvent(1),'Tooltip','Next key event');

            sg1 = uigridlayout(lg,[1 2]);  sg1.Layout.Row = 5;  sg1.Padding = [0 0 0 0];
            sg1.ColumnWidth = {150,'1x'};
            app.lblSlow = uilabel(sg1,'Text','Slow motion: 300x');
            app.slSlow = uislider(sg1,'Limits',[20 1000],'Value',300,'MajorTicks',[],'MinorTicks',[]);
            app.slSlow.ValueChangingFcn = @(~,e) set(app.lblSlow,'Text',sprintf('Slow motion: %.0fx',e.Value));
            app.slSlow.ValueChangedFcn  = @(s,~) set(app.lblSlow,'Text',sprintf('Slow motion: %.0fx',s.Value));

            sg2 = uigridlayout(lg,[1 2]);  sg2.Layout.Row = 6;  sg2.Padding = [0 0 0 0];
            sg2.ColumnWidth = {150,'1x'};
            app.lblScrub = uilabel(sg2,'Text','Crank angle: 0 deg');
            app.slScrub = uislider(sg2,'Limits',[0 720],'Value',0,'MajorTicks',[0 180 360 540 720],'MinorTicks',[]);
            app.slScrub.ValueChangingFcn = @(~,e) app.onScrub(e.Value);
            app.slScrub.ValueChangedFcn  = @(s,~) app.onScrub(s.Value);

            app.txtNarr = uitextarea(lg,'Editable','off','FontSize',12);
            app.txtNarr.Layout.Row = 7;
            app.txtCoach = uitextarea(lg,'Editable','off','FontSize',11, ...
                'Value',{'COACH','Drag a slider or tick an upgrade to see what it does.','Then watch how your engine changes.'});
            app.txtCoach.Layout.Row = 8;

            ptabs = uitabgroup(fg);  ptabs.Layout.Column = 2;
            tPlots = uitab(ptabs,'Title','Cycle plots (hover for explanations)');
            tSheet = uitab(ptabs,'Title','Key numbers');
            pg = uigridlayout(tPlots,[3 2]);  pg.Padding = [2 2 2 2];
            names = {'axPV','axP','axT','axM','axFlow','axEn'};
            for i = 1:6
                ax = uiaxes(pg);
                ax.Layout.Row = ceil(i/2);  ax.Layout.Column = 2 - mod(i,2);
                styleAxes(ax);  setInteractions(ax);
                app.(names{i}) = ax;
            end
            sg = uigridlayout(tSheet,[1 1]);
            app.txtSheet = uitextarea(sg,'Editable','off','FontName','Courier New','FontSize',13);
            app.styleViewButtons();
        end

        % -------------------------------------------------------- Missions
        function buildMissions(app, tab)
            M = missionList();
            fg = uigridlayout(tab,[1 2]);  fg.ColumnWidth = {'0.8x','1.2x'};
            lg = uigridlayout(fg,[3 1]);  lg.Layout.Column = 1;  lg.RowHeight = {24,175,'1x'};
            uilabel(lg,'Text','MISSIONS','FontWeight','bold','FontSize',14);
            app.lbMission = uilistbox(lg,'Items',missionTitles(M,app.Stars),'ItemsData',num2cell(1:numel(M)), ...
                'Value',1,'FontSize',14,'ValueChangedFcn',@(~,~) app.onMission());
            app.axTrophy = uiaxes(lg);  styleAxes(app.axTrophy);

            rg = uigridlayout(fg,[6 1]);  rg.Layout.Column = 2;
            rg.RowHeight = {104,225,52,30,40,'1x'};
            app.txtBrief = uitextarea(rg,'Editable','off','FontSize',13);
            app.tblMission = uitable(rg,'ColumnName',{'Goal','Target','Your build','Result'}, ...
                'ColumnWidth',{300,150,130,80},'RowName',{},'FontSize',13);
            app.lblHint = uilabel(rg,'Text','','WordWrap','on','FontSize',15,'FontWeight','bold', ...
                'FontColor',[0.10 0.30 0.60],'VerticalAlignment','top');
            app.lblStars = uilabel(rg,'Text','','FontSize',14,'FontWeight','bold');
            app.btnSubmit = uibutton(rg,'Text','Submit design','FontWeight','bold', ...
                'BackgroundColor',[0.2 0.55 0.3],'FontColor','w','ButtonPushedFcn',@(~,~) app.onSubmit());
            app.onMissionSelectText();
            app.updateTrophy();
        end

        % ---------------------------------------------------------- Arena
        function buildArena(app, tab)
            fg = uigridlayout(tab,[1 2]);  fg.ColumnWidth = {'0.8x','1.2x'};
            lg = uigridlayout(fg,[6 1]);  lg.Layout.Column = 1;
            lg.RowHeight = {30,70,200,28,28,40};
            app.ddObj = uidropdown(lg,'Items',{'Max horsepower','Best fuel economy','Hot-day survivor','All-rounder'}, ...
                'ItemsData',{'power','economy','survivor','balanced'},'Value','power', ...
                'ValueChangedFcn',@(~,~) app.onObjective());
            app.txtLocks = uitextarea(lg,'Editable','off','FontSize',12);
            app.gaugeArena = uigauge(lg,'semicircular','Limits',[0 100]);
            try
                app.gaugeArena.ScaleColors = {[0.85 0.2 0.2],[0.95 0.75 0.2],[0.3 0.7 0.3]};
                app.gaugeArena.ScaleColorLimits = [0 40; 40 70; 70 100];
            catch
            end
            app.lblStock = uilabel(lg,'Text','','FontWeight','bold');
            app.lblBest = uilabel(lg,'Text','','FontWeight','bold');
            uibutton(lg,'Text','Lock in this design','FontWeight','bold', ...
                'BackgroundColor',[0.2 0.55 0.3],'FontColor','w','ButtonPushedFcn',@(~,~) app.onLock());

            rg = uigridlayout(fg,[3 1]);  rg.Layout.Column = 2;
            rg.RowHeight = {200,70,'1x'};
            app.axArena = uiaxes(rg);  styleAxes(app.axArena);
            app.txtTips = uitextarea(rg,'Editable','off','FontSize',12);
            app.tblBoard = uitable(rg,'ColumnName',{'Objective','Score','Grade','Power (hp)','Build'}, ...
                'ColumnWidth',{130,60,60,80,'auto'},'RowName',{});
        end

        % ----------------------------------------------------------- Dyno
        function buildDyno(app, tab)
            fg = uigridlayout(tab,[3 1]);  fg.RowHeight = {38,'1x',112};
            cg = uigridlayout(fg,[1 5]);  cg.Padding = [0 0 0 0];
            cg.ColumnWidth = {230,110,100,150,'1x'};
            app.ddDyno = uidropdown(cg,'Items',{'Power and torque','Fuel economy (BSFC)','Knock margin', ...
                'Coolant temperature','3D tuning map'}, ...
                'ItemsData',{'power','bsfc','knock','cool','map'},'Value','power', ...
                'ValueChangedFcn',@(~,~) app.onDynoView());
            uibutton(cg,'Text','Pin this build','ButtonPushedFcn',@(~,~) app.onPin(), ...
                'Tooltip','Keep this curve on the chart so you can compare it with later changes');
            uibutton(cg,'Text','Clear pin','ButtonPushedFcn',@(~,~) app.onClearPin());
            app.btnMap = uibutton(cg,'Text','Generate map','FontWeight','bold','Visible','off', ...
                'BackgroundColor',[0.2 0.55 0.3],'FontColor','w','ButtonPushedFcn',@(~,~) app.onMap());
            app.lblMap = uilabel(cg,'Text','','Visible','off');

            app.pnlDyno = uipanel(fg,'BorderType','none');  app.pnlDyno.Layout.Row = 2;
            app.pnlMap  = uipanel(fg,'BorderType','none');  app.pnlMap.Layout.Row = 2;
            gd = uigridlayout(app.pnlDyno,[1 1]);  gd.Padding = [0 0 0 0];  app.axDyno = uiaxes(gd);
            gm = uigridlayout(app.pnlMap,[1 1]);   gm.Padding = [0 0 0 0];  app.axMap  = uiaxes(gm);
            styleAxes(app.axDyno);  setInteractions(app.axDyno);  styleAxes(app.axMap);
            app.pnlMap.Visible = 'off';
            app.tblDyno = uitable(fg,'ColumnName',{'Build','Peak torque','Peak power','Best BSFC','Knocks at'}, ...
                'ColumnWidth',{130,150,150,120,'auto'},'RowName',{},'FontSize',13);
        end

        function buildGuide(app, tab)
            g = uigridlayout(tab,[1 1]);
            uitextarea(g,'Editable','off','FontSize',14,'Value',guideText(app.P));
        end

        % ======================================================= callbacks
        function onSliding(app, nm, v)
            app.LB.(nm).Text = ctrlLabel(nm, v);
            app.txtCoach.Value = ctrlHelpLines(nm);
        end

        function onSlid(app, nm)
            app.LastTouched = nm;
            app.runModel();
        end

        function onToggle(app, nm)
            app.txtCoach.Value = ctrlHelpLines(nm);
            app.LastTouched = nm;
            app.runModel();
        end

        function onReset(app)
            specs = ctrlSpec();
            for i = 1:numel(specs)
                nm = specs(i).name;
                if isOn(app.SL.(nm)), app.SL.(nm).Value = specs(i).default; end
            end
            tg = togSpec();
            for i = 1:numel(tg)
                nm = tg(i).name;
                if isOn(app.CB.(nm)), app.CB.(nm).Value = false; end
            end
            app.LastTouched = '';
            app.runModel();
        end

        function onClose(app)
            app.stopAnim();
            delete(app.Fig);
        end

        function onTab(app, e)
            switch e.NewValue.Title
                case 'Missions',         newMode = 'mission';
                case 'Challenge Arena',  newMode = 'arena';
                case 'Dyno Room',        newMode = 'dyno';
                otherwise,               newMode = 'free';
            end
            if ~strcmp(newMode, app.Mode)
                app.Mode = newMode;
                app.LastTouched = '';
                app.runModel();
            end
        end

        function sc = scenario(app)
            sc = [];
            switch app.Mode
                case 'mission'
                    M = missionList();  i = app.lbMission.Value;
                    sc = struct('rpm',M(i).rpm,'hot',M(i).hot);
                case 'arena'
                    L = objLocks(app.ddObj.Value);
                    sc = struct('rpm',L.rpm,'hot',L.hot);
            end
        end

        function applyLocks(app)
            sc = app.scenario();
            if isempty(sc)
                app.SL.rpm.Enable = 'on';  app.CB.hot.Enable = 'on';
            else
                app.SL.rpm.Value = sc.rpm;  app.CB.hot.Value = logical(sc.hot);
                app.SL.rpm.Enable = 'off';  app.CB.hot.Enable = 'off';
            end
            app.refreshLabels();
        end

        function refreshLabels(app)
            names = fieldnames(app.SL);
            for i = 1:numel(names)
                app.LB.(names{i}).Text = ctrlLabel(names{i}, app.SL.(names{i}).Value);
            end
        end

        function syncParams(app)
            P = app.P;
            P.rpm = app.SL.rpm.Value;
            P.MAP = (25 + 0.76*app.SL.thr.Value)*1e3;        % throttle 0-100 % -> 25-101 kPa
            P.spark = app.SL.spark.Value;
            P.AFR = app.SL.afr.Value;
            P.CR = app.SL.cr.Value;
            P.liftScale = 1 + 0.25*double(app.CB.cam.Value);  % performance cam
            P.coolCap   = 1 + 0.40*double(app.CB.rad.Value);  % big radiator
            P.Tamb = 298.15 + 17*double(app.CB.hot.Value);    % 25 C or 42 C
            P.Tin = P.Tamb + 12;
            app.P = P;
        end

        function v = sliderValues(app)
            v = struct();
            names = fieldnames(app.SL);
            for i = 1:numel(names), v.(names{i}) = app.SL.(names{i}).Value; end
            names = fieldnames(app.CB);
            for i = 1:numel(names), v.(names{i}) = double(app.CB.(names{i}).Value); end
        end

        function m = metrics(app)
            m = struct('hp',app.R.Pb8*1.341,'tq',8*app.R.Tb*0.73756,'bsfc',app.R.bsfc, ...
                'pmax',app.R.pmax,'KI',app.R.KI,'Tcool',app.R.Tcool,'Texh',app.R.Texh,'score',app.S.total);
        end

        function runModel(app)
            app.stopAnim();
            app.lblStatus.Text = 'Computing...';  drawnow limitrate;
            app.applyLocks();
            app.syncParams();
            t0 = tic;
            app.R = engine_model(app.P);
            obj = 'balanced';
            if strcmp(app.Mode, 'arena'), obj = app.ddObj.Value; end
            app.S = engine_score(app.R, app.P, obj);
            app.updateAll(toc(t0));
        end

        function updateAll(app, tcpu)
            app.updatePlots();
            app.updateSheet();
            app.updateScoreCard();
            app.updateCoachResult();
            app.updateMission();
            app.updateArena();
            app.LastStage = "";
            app.showAt(app.Phase);
            if isempty(app.R.warn), st = 'No faults.';
            else, st = sprintf('%d warning(s) - see Key numbers.', numel(app.R.warn)); end
            app.lblStatus.Text = sprintf('Computed in %.2f s. %s', tcpu, st);
            app.PrevM = app.metrics();
            app.PrevVals = app.sliderValues();
            app.updateDyno();        % last: takes about a second when the Dyno tab is open
        end

        function updateCoachResult(app)
            nm = app.LastTouched;
            if isempty(app.PrevM) || isempty(nm) || ~isfield(app.PrevVals, nm), return; end
            cur = app.sliderValues();
            if abs(cur.(nm) - app.PrevVals.(nm)) < 1e-9, return; end
            M0 = app.PrevM;  M1 = app.metrics();
            L = ctrlHelpLines(nm);
            L{end+1} = sprintf('YOUR CHANGE: %s -> %s', valStr(nm,app.PrevVals.(nm)), valStr(nm,cur.(nm)));
            L{end+1} = sprintf('Power %+.0f hp | Peak p %+.1f bar | Knock %+.2f | Coolant %+.0f K', ...
                M1.hp-M0.hp, M1.pmax-M0.pmax, M1.KI-M0.KI, M1.Tcool-M0.Tcool);
            L{end+1} = sprintf('Engine score %.0f -> %.0f', M0.score, M1.score);
            app.txtCoach.Value = L;
        end

        % ============================================== animation controls
        function onPlay(app)
            if app.Playing, app.stopAnim(); return; end
            app.Playing = true;  app.btnPlay.Text = 'Pause';
            app.LastTick = tic;
            app.Tmr = timer('ExecutionMode','fixedSpacing','Period',0.04,'BusyMode','drop', ...
                'Tag','EngineLabAnim','TimerFcn',@(~,~) app.tick(),'ErrorFcn',@(~,~) app.stopAnim());
            start(app.Tmr);
        end

        function tick(app)
            if ~isvalid(app) || isempty(app.Fig) || ~isvalid(app.Fig) || ~app.Playing, return; end
            dt = min(toc(app.LastTick), 0.1);  app.LastTick = tic;
            % the crank turns at true engine speed divided by the slow-motion factor
            app.showAt(app.Phase + 6*app.P.rpm*dt/app.slSlow.Value);
            drawnow limitrate;
        end

        function stopAnim(app)
            app.Playing = false;
            if ~isempty(app.Tmr)
                try, stop(app.Tmr); delete(app.Tmr); catch, end
            end
            app.Tmr = [];
            try
                if ~isempty(app.Fig) && isvalid(app.Fig) && ~isempty(app.btnPlay) && isvalid(app.btnPlay)
                    app.btnPlay.Text = 'Play';
                end
            catch
            end
        end

        function stepBy(app, dir)
            app.stopAnim();
            app.showAt(app.Phase + dir*5);
        end

        function onScrub(app, v)
            app.stopAnim();
            app.showAt(v);
        end

        function [ang, nm] = events(app)
            R = app.R;  P = app.P;
            ev = {0,                    'TDC - top of the intake stroke'; ...
                  mod(P.ivo,720),       'Intake valve opens'; ...
                  180,                  'BDC - end of intake'; ...
                  R.ivc,                'Intake valve closes'; ...
                  R.thSpark,            'Spark fires'; ...
                  360,                  'TDC - end of compression'; ...
                  R.thPmax,             'Peak cylinder pressure'; ...
                  P.evo,                'Exhaust valve opens'; ...
                  540,                  'BDC - end of power stroke'; ...
                  mod(P.evo+P.edur,720),'Exhaust valve closes'};
            [ang, ix] = sort(cell2mat(ev(:,1)));
            nm = ev(ix,2);
        end

        function jumpEvent(app, dir)
            app.stopAnim();
            [ang, nm] = app.events();
            t = app.Phase;
            if dir > 0
                j = find(ang > t + 0.3, 1, 'first');  if isempty(j), j = 1; end
            else
                j = find(ang < t - 0.3, 1, 'last');   if isempty(j), j = numel(ang); end
            end
            app.showAt(ang(j));
            k = app.Frame;
            app.txtNarr.Value = {sprintf('EVENT: %s  (%.0f deg)', nm{j}, ang(j)); char(app.R.story(k))};
            app.LastStage = app.R.stage(k);
        end

        function showAt(app, theta)
            theta = mod(theta, 720);
            app.Phase = theta;
            k = min(numel(app.R.th) - 1, floor(theta/app.P.dth + 1e-9) + 1);
            app.Frame = k;
            app.showFrame(k);
        end

        function onView(app, mode)
            app.ViewMode = mode;
            app.pnl2.Visible = onoff(strcmp(mode,'2d'));
            app.pnl3.Visible = onoff(strcmp(mode,'3d'));
            app.pnlV.Visible = onoff(strcmp(mode,'v8'));
            app.styleViewButtons();
            app.showAt(app.Phase);
        end

        function styleViewButtons(app)
            modes = {'2d','3d','v8'};
            for i = 1:3
                if strcmp(app.ViewMode, modes{i})
                    app.btnView(i).BackgroundColor = [0.2 0.45 0.8];  app.btnView(i).FontColor = [1 1 1];
                else
                    app.btnView(i).BackgroundColor = [0.96 0.96 0.96];  app.btnView(i).FontColor = [0 0 0];
                end
            end
        end

        function ensureView(app)
            switch app.ViewMode
                case '2d', if ~app.Built.v2, app.buildAnim2D(); app.Built.v2 = true; end
                case '3d', if ~app.Built.v3, app.buildAnim3D(); app.Built.v3 = true; end
                case 'v8', if ~app.Built.v8, app.buildAnimV8(); app.Built.v8 = true; end
            end
        end

        function showFrame(app, k)
            R = app.R;  th = R.th(k);
            app.ensureView();
            switch app.ViewMode
                case '2d', app.frame2D(k);
                case '3d', app.frame3D(k);
                case 'v8', app.frameV8(k);
            end
            st = R.stage(k);
            app.gStage.Text = shortStage(char(st));  app.gStage.FontColor = stageColor(char(st));
            app.gTheta.Text = sprintf('%.0f%s CA', th, char(176));
            app.gP.Text = sprintf('%.1f bar', R.p(k)/1e5);
            if R.p(k)/1e5 > 85, app.gP.FontColor = [0.85 0 0]; else, app.gP.FontColor = [0.1 0.1 0.1]; end
            app.gT.Text = sprintf('%.0f K', R.T(k));
            app.gM.Text = sprintf('%.3f g', R.m(k)*1e3);
            if st ~= app.LastStage
                app.LastStage = st;
                app.txtNarr.Value = {char(st); char(R.story(k))};
            end
            app.lblScrub.Text = sprintf('Crank angle: %.0f deg', th);
            app.slScrub.Value = min(th, 720);
            set(app.G.cPV,'XData',R.V(k)*1e3,'YData',R.p(k)/1e5);
            set(app.G.cP,'XData',th,'YData',R.p(k)/1e5);
            set(app.G.cT,'XData',th,'YData',R.T(k));
            set(app.G.cM,'XData',th,'YData',R.m(k)*1e3);
            set(app.G.cF,'XData',th,'YData',R.mi(k)*1e3);
        end

        % ============================================== 2D cutaway animation
        function buildAnim2D(app)
            ax = app.axCyl;  clear_ax(ax);  hold(ax,'on');
            g = app.R.geo;  B = g.bore*1e3;  a = g.a*1e3;  l = g.rod*1e3;
            hcl = g.Vc/g.Ap*1e3;  ch = 35;  yH = a + l + ch + hcl;
            G = app.G;  G.B = B; G.a = a; G.l = l; G.ch = ch; G.yH = yH;
            blk = [0.60 0.60 0.66];  tw = 14;  hd = 30;
            xI = -B/4;  xE = B/4;  wv = B*0.26;
            patch(ax,'XData',[-B/2-tw -B/2 -B/2 -B/2-tw],'YData',[-a-45 -a-45 yH+hd yH+hd],'FaceColor',blk,'EdgeColor','none');
            patch(ax,'XData',[B/2 B/2+tw B/2+tw B/2],'YData',[-a-45 -a-45 yH+hd yH+hd],'FaceColor',blk,'EdgeColor','none');
            patch(ax,'XData',[-B/2-tw B/2+tw B/2+tw -B/2-tw],'YData',[yH yH yH+hd yH+hd],'FaceColor',blk,'EdgeColor','none');
            cI = [0.78 0.87 1];  cE = [1 0.82 0.78];
            patch(ax,'XData',xI+[-wv/2 wv/2 wv/2 -wv/2],'YData',[yH yH yH+hd yH+hd],'FaceColor',cI,'EdgeColor','none');
            patch(ax,'XData',xE+[-wv/2 wv/2 wv/2 -wv/2],'YData',[yH yH yH+hd yH+hd],'FaceColor',cE,'EdgeColor','none');
            patch(ax,'XData',[-B/2-tw-25 xI+wv/2 xI+wv/2 -B/2-tw-25],'YData',[yH+hd yH+hd yH+hd+28 yH+hd+28],'FaceColor',cI,'EdgeColor','none');
            patch(ax,'XData',[xE-wv/2 B/2+tw+25 B/2+tw+25 xE-wv/2],'YData',[yH+hd yH+hd yH+hd+28 yH+hd+28],'FaceColor',cE,'EdgeColor','none');
            text(ax,-B/2-tw-24,yH+hd+40,'INTAKE','Color',[0 0.35 0.75],'FontWeight','bold','FontSize',10);
            text(ax, B/2+tw+24,yH+hd+40,'EXHAUST','Color',[0.75 0.2 0.1],'FontWeight','bold','FontSize',10,'HorizontalAlignment','right');
            G.gas  = patch(ax,'XData',[-B/2 B/2 B/2 -B/2],'YData',[0 0 1 1],'FaceColor',[0.6 0.8 1],'EdgeColor','none');
            G.pist = patch(ax,'XData',[-B/2+1 B/2-1 B/2-1 -B/2+1],'YData',[0 0 1 1],'FaceColor',[0.82 0.82 0.86],'EdgeColor','k','LineWidth',1);
            G.ring1 = plot(ax,[-B/2+1 B/2-1],[0 0],'k','LineWidth',1.5);
            G.ring2 = plot(ax,[-B/2+1 B/2-1],[0 0],'k','LineWidth',1.5);
            t = linspace(0,2*pi,100);
            plot(ax,a*cos(t),a*sin(t),'Color',[0.65 0.65 0.65],'LineWidth',1);
            G.arm = plot(ax,[0 0],[0 0],'Color',[0.25 0.25 0.3],'LineWidth',7);
            G.rod = plot(ax,[0 0],[0 0],'Color',[0.1 0.1 0.1],'LineWidth',4);
            G.pin = plot(ax,0,0,'o','MarkerFaceColor','y','MarkerEdgeColor','k','MarkerSize',9);
            plot(ax,0,0,'ko','MarkerFaceColor',[0.3 0.3 0.3],'MarkerSize',8);
            plot(ax,[0 0],[yH-2 yH+hd+25],'Color',[0.25 0.25 0.25],'LineWidth',6);
            G.spark = plot(ax,0,yH-5,'*','MarkerSize',18,'Color',[1 0.6 0],'LineWidth',2,'Visible','off');
            G.stemI = plot(ax,[xI xI],[yH yH+hd+20],'k','LineWidth',3);
            G.stemE = plot(ax,[xE xE],[yH yH+hd+20],'k','LineWidth',3);
            G.vI = patch(ax,'XData',xI+[-wv/2 wv/2 wv/2 -wv/2],'YData',[0 0 1 1],'FaceColor',[0.6 0.6 0.6],'EdgeColor','k');
            G.vE = patch(ax,'XData',xE+[-wv/2 wv/2 wv/2 -wv/2],'YData',[0 0 1 1],'FaceColor',[0.6 0.6 0.6],'EdgeColor','k');
            G.qI = quiver(ax,xI+wv/3,yH+hd+22,0,-0.001,0,'LineWidth',3,'Color',[0 0.4 0.8],'MaxHeadSize',2.5);
            G.qE = quiver(ax,xE+wv/3,yH+4,0,0.001,0,'LineWidth',3,'Color',[0.8 0.2 0.1],'MaxHeadSize',2.5);
            yb = -a-72;
            patch(ax,'Faces',[1 2 3 4],'Vertices',[-B/2 yb; B/2 yb; B/2 yb+9; -B/2 yb+9], ...
                'FaceVertexCData',[0.55 0.8 1; 1 0.25 0; 1 0.25 0; 0.55 0.8 1],'FaceColor','interp','EdgeColor','k');
            text(ax,-B/2,yb-9,'300 K','FontSize',9,'HorizontalAlignment','left');
            text(ax, B/2,yb-9,'2800 K (gas color)','FontSize',9,'HorizontalAlignment','right');
            G.mref = max(abs([app.R.mi; app.R.mo]));
            hold(ax,'off');
            set(ax,'DataAspectRatio',[1 1 1],'XTick',[],'YTick',[],'Box','on', ...
                'XLim',[-B/2-tw-30 B/2+tw+30],'YLim',[yb-22 yH+hd+55]);
            title(ax,'2D cutaway');
            app.G = G;
        end

        function frame2D(app, k)
            R = app.R;  G = app.G;  th = R.th(k);
            a = G.a;  l = G.l;  yH = G.yH;
            al = th*pi/180;  px = a*sin(al);  py = a*cos(al);
            s = a*cos(al) + sqrt(l^2 - a^2*sin(al)^2);
            yC = s + G.ch;
            set(G.arm,'XData',[0 px],'YData',[0 py]);
            set(G.rod,'XData',[px 0],'YData',[py s]);
            set(G.pin,'XData',px,'YData',py);
            set(G.pist,'YData',[s-30 s-30 yC yC]);
            set(G.ring1,'YData',[yC-7 yC-7]);  set(G.ring2,'YData',[yC-13 yC-13]);
            f = min(max((R.T(k)-300)/2500,0),1);
            set(G.gas,'YData',[yC yC yH yH],'FaceColor',(1-f)*[0.55 0.8 1] + f*[1 0.25 0]);
            dI = R.liftI(k)*1.5;  dE = R.liftE(k)*1.5;
            set(G.vI,'YData',[yH-dI-5 yH-dI-5 yH-dI yH-dI],'FaceColor',valve_color(dI));
            set(G.vE,'YData',[yH-dE-5 yH-dE-5 yH-dE yH-dE],'FaceColor',valve_color(dE));
            set(G.stemI,'YData',[yH-dI yH+50]);  set(G.stemE,'YData',[yH-dE yH+50]);
            ni = max(1e-3, 26*min(1, abs(R.mi(k))/G.mref));
            ne = max(1e-3, 26*min(1, abs(R.mo(k))/G.mref));
            set(G.qI,'VData',-sign(R.mi(k)+eps)*ni);
            set(G.qE,'VData', sign(R.mo(k)+eps)*ne);
            if th >= R.thSpark && th < R.thSpark + 6, set(G.spark,'Visible','on'); else, set(G.spark,'Visible','off'); end
        end

        % ================================================== workshop plots
        function updatePlots(app)
            R = app.R;  P = app.P;  th = R.th;
            sc = stroke_colors();  nm = {'Intake','Compression','Power','Exhaust'};
            whole = true(size(th));

            ax = app.axPV;  clear_ax(ax);  hold(ax,'on');
            for s = 1:4
                idx = th >= (s-1)*180 & th <= s*180;
                h = plot(ax,R.V(idx)*1e3,R.p(idx)/1e5,'Color',sc(s,:),'LineWidth',2,'DisplayName',nm{s});
                setTips(h, tipRows(R, idx));
            end
            app.G.cPV = plot(ax,NaN,NaN,'ko','MarkerFaceColor','y','MarkerSize',9,'HandleVisibility','off');
            hold(ax,'off');  set(ax,'XScale','log','YScale','log');
            legend(ax,'Location','northeast','FontSize',9);
            title(ax,'Pressure vs volume');  xlabel(ax,'Volume (L)');  ylabel(ax,'Pressure (bar)');

            ax = app.axP;  clear_ax(ax);  yl = [0 ceil(1.12*R.pmax/10)*10];
            ylim(ax,yl);  xlim(ax,[0 720]);  hold(ax,'on');  add_bands(ax,yl,true);
            ev = {mod(P.ivo,720),'IVO'; R.ivc,'IVC'; P.evo,'EVO'; mod(P.evo+P.edur,720),'EVC'; R.thSpark,'Spark'};
            for j = 1:size(ev,1)
                al = 'right';  if ev{j,1} > 600 || strcmp(ev{j,2},'Spark'), al = 'left'; end
                xline(ax,ev{j,1},'--',ev{j,2},'Color',[0.35 0.35 0.35],'FontSize',9, ...
                    'LabelHorizontalAlignment',al,'LabelVerticalAlignment','middle');
            end
            h = plot(ax,th,R.p/1e5,'Color',[0.1 0.25 0.8],'LineWidth',2);  setTips(h, tipRows(R, whole));
            app.G.cP = plot(ax,NaN,NaN,'ko','MarkerFaceColor','y','MarkerSize',9);
            hold(ax,'off');
            title(ax,'Cylinder pressure');  xlabel(ax,'Crank angle (deg)');  ylabel(ax,'Pressure (bar)');

            ax = app.axT;  clear_ax(ax);  yl = [0 ceil(1.12*R.Tmax/500)*500];
            ylim(ax,yl);  xlim(ax,[0 720]);  hold(ax,'on');  add_bands(ax,yl,false);
            h = plot(ax,th,R.T,'Color',[0.85 0.25 0.1],'LineWidth',2);  setTips(h, tipRows(R, whole));
            app.G.cT = plot(ax,NaN,NaN,'ko','MarkerFaceColor','y','MarkerSize',9);
            hold(ax,'off');
            title(ax,'Gas temperature');  xlabel(ax,'Crank angle (deg)');  ylabel(ax,'Temperature (K)');

            ax = app.axM;  clear_ax(ax);  yl = [0 1.15*max(R.m)*1e3];
            ylim(ax,yl);  xlim(ax,[0 720]);  hold(ax,'on');  add_bands(ax,yl,false);
            h = plot(ax,th,R.m*1e3,'Color',[0.1 0.5 0.2],'LineWidth',2);  setTips(h, tipRows(R, whole));
            app.G.cM = plot(ax,NaN,NaN,'ko','MarkerFaceColor','y','MarkerSize',9);
            hold(ax,'off');
            title(ax,'Gas in the cylinder');  xlabel(ax,'Crank angle (deg)');  ylabel(ax,'Mass (g)');

            ax = app.axFlow;  clear_ax(ax);
            fI = R.mi*1e3;  fE = -R.mo*1e3;
            yl = [min(0,min([fI;fE]))*1.15, max(1,max([fI;fE]))*1.15];
            ylim(ax,yl);  xlim(ax,[0 720]);  hold(ax,'on');  add_bands(ax,yl,false);
            h1 = plot(ax,th,fI,'Color',[0 0.4 0.8],'LineWidth',2,'DisplayName','Intake valve');
            h2 = plot(ax,th,fE,'Color',[0.8 0.2 0.1],'LineWidth',2,'DisplayName','Exhaust valve');
            setTips(h1, tipRows(R, whole));  setTips(h2, tipRows(R, whole));
            app.G.cF = plot(ax,NaN,NaN,'ko','MarkerFaceColor','y','MarkerSize',9,'HandleVisibility','off');
            hold(ax,'off');  legend(ax,'Location','northeast','FontSize',9);
            title(ax,'Valve flow (+ in, - out)');
            xlabel(ax,'Crank angle (deg)');  ylabel(ax,'Flow (g/s)');

            ax = app.axEn;  clear_ax(ax);
            E = R.E;  Ef = R.mfuel*P.LHV;
            J = [E.W, E.Qw, -E.Hnet, E.dU, Ef-E.Qc];
            pc = 100*J/Ef;
            lab = {'Useful work','Wall heat','Exhaust heat','Stored','Unburned fuel'};
            bh = barh(ax,1:5,pc);  bh.FaceColor = 'flat';
            bh.CData = [0.2 0.6 0.3; 0.9 0.5 0.1; 0.8 0.2 0.15; 0.5 0.5 0.5; 0.6 0.4 0.7];
            ax.YTick = 1:5;  ax.YTickLabel = lab;  ax.YDir = 'reverse';
            xlim(ax,[min(0,min(pc)*1.5), max(pc)*1.5]);
            for i = 1:5
                text(ax,max(pc(i),0)+0.02*max(pc),i,sprintf(' %.0f%%',pc(i)),'FontSize',10,'VerticalAlignment','middle');
            end
            title(ax,'Where the fuel energy goes');
            xlabel(ax,'% of fuel energy');

            app.Built = struct('v2',false,'v3',false,'v8',false);
            app.ensureView();
        end

        % ====================================================== read-outs
        function updateSheet(app)
            R = app.R;  P = app.P;  L = {};
            L{end+1} = sprintf('%.0f rpm | throttle %.0f %% | spark %.0f deg | AFR %.1f | CR %.1f', ...
                P.rpm, app.SL.thr.Value, P.spark, P.AFR, P.CR);
            L{end+1} = '';
            L{end+1} = sprintf('Power            %5.0f hp   (%.0f kW)', R.Pb8*1.341, R.Pb8);
            L{end+1} = sprintf('Torque           %5.0f lb-ft', 8*R.Tb*0.73756);
            L{end+1} = sprintf('Fuel use (BSFC)  %5.0f g/kWh', R.bsfc);
            L{end+1} = sprintf('Efficiency       %5.1f %%', 100*R.etaB);
            L{end+1} = sprintf('Peak pressure    %5.1f bar', R.pmax);
            L{end+1} = sprintf('Peak gas temp    %5.0f K', R.Tmax);
            L{end+1} = sprintf('Knock index      %5.2f   (1.0 = knock)', R.KI);
            L{end+1} = sprintf('Coolant          %5.0f C', R.Tcool-273.15);
            L{end+1} = sprintf('Exhaust gas      %5.0f C', R.Texh-273.15);
            L{end+1} = '';
            L{end+1} = sprintf('Model checks: mass error %.0e, energy error %.0e', R.val.massErr, R.val.energyErr);
            if ~isempty(R.warn)
                L{end+1} = '';
                L = [L, cellfun(@(s) ['WARNING: ' s], R.warn, 'UniformOutput', false)];
            end
            app.txtSheet.Value = L;
        end

        function updateScoreCard(app)
            ax = app.axScore;  clear_ax(ax);  S = app.S;  v = S.sub;
            col = zeros(4,3);
            for i = 1:4
                if v(i) >= 70, col(i,:) = [0.3 0.7 0.3];
                elseif v(i) >= 40, col(i,:) = [0.95 0.75 0.2];
                else, col(i,:) = [0.85 0.25 0.2]; end
            end
            bh = barh(ax,1:4,v);  bh.FaceColor = 'flat';  bh.CData = col;
            ax.YTick = 1:4;  ax.YTickLabel = S.labels;  ax.YDir = 'reverse';  xlim(ax,[0 112]);
            for i = 1:4
                text(ax,v(i)+2,i,sprintf('%.0f',v(i)),'FontWeight','bold','FontSize',10);
            end
            title(ax,sprintf('ENGINE SCORE  %.0f / 100    Grade %s',S.total,S.grade));
            if ~isempty(S.flags)
                head = ['FAULT: ' strjoin(S.flags, ', ')];  app.lblFlags.FontColor = [0.75 0.1 0.1];
            elseif ~isempty(app.R.warn)
                head = ['Warning: ' app.R.warn{1}];  app.lblFlags.FontColor = [0.75 0.45 0.0];
            else
                head = 'No faults.';  app.lblFlags.FontColor = [0.1 0.5 0.1];
            end
            app.lblFlags.Text = {head, S.tips{1}};
        end

        % ================================================ 3D single cylinder
        function buildAnim3D(app)
            ax = app.axCyl3;  clear_ax(ax);  hold(ax,'on');
            g = app.R.geo;  B = g.bore*1e3;  a = g.a*1e3;  l = g.rod*1e3;
            hcl = g.Vc/g.Ap*1e3;  ch = 35;  yH = a + l + ch + hcl;  Rr = B/2;  n = 28;
            u = [0 1];  pv = [1 0];
            H = struct('B',B,'a',a,'l',l,'ch',ch,'yH',yH,'Rr',Rr,'n',n,'u',u,'pv',pv);
            light(ax,'Position',[-1 -2 2],'Style','infinite');
            zb = l - a - 40;
            [X,Y,Z] = tubeMesh([zb yH],[Rr Rr],u,pv,0,0,n);
            surf(ax,X,Y,Z,'FaceColor',[0.55 0.62 0.80],'FaceAlpha',0.12,'EdgeColor','none');
            ph = linspace(0,2*pi,60);
            plot3(ax,Rr*sin(ph),Rr*cos(ph),yH*ones(size(ph)),'Color',[0.35 0.35 0.45],'LineWidth',1.5);
            plot3(ax,Rr*sin(ph),Rr*cos(ph),zb*ones(size(ph)),'Color',[0.55 0.55 0.65],'LineWidth',1);
            plot3(ax,a*sin(ph),zeros(size(ph)),a*cos(ph),'Color',[0.7 0.7 0.7],'LineWidth',1);
            H.main  = plot3(ax,[0 0],[-70 70],[0 0],'Color',[0.35 0.35 0.40],'LineWidth',9);
            H.web1  = plot3(ax,[0 0],[-28 -28],[0 0],'Color',[0.25 0.25 0.30],'LineWidth',9);
            H.web2  = plot3(ax,[0 0],[28 28],[0 0],'Color',[0.25 0.25 0.30],'LineWidth',9);
            H.pinL  = plot3(ax,[0 0],[-28 28],[0 0],'Color',[0.85 0.70 0.10],'LineWidth',9);
            H.rod   = plot3(ax,[0 0],[0 0],[0 0],'Color',[0.15 0.15 0.15],'LineWidth',6);
            H.wrist = plot3(ax,0,0,0,'o','MarkerFaceColor','y','MarkerEdgeColor','k','MarkerSize',7);
            [X,Y,Z] = tubeMesh([yH-hcl yH-hcl yH-hcl-55],[0 Rr-1 Rr-1],u,pv,0,0,n);
            H.pist = surf(ax,X,Y,Z,'FaceColor',[0.82 0.82 0.88],'EdgeColor','none','FaceLighting','gouraud','SpecularStrength',0.4);
            [X,Y,Z] = tubeMesh([yH-hcl yH],[Rr-0.5 Rr-0.5],u,pv,0,0,n);
            H.gas = surf(ax,X,Y,Z,'FaceColor',[0.6 0.8 1],'FaceAlpha',0.4,'EdgeColor','none');
            rv = B*0.13;  H.rv = rv;  H.xI = -B/4;  H.xE = B/4;
            [X,Y,Z] = tubeMesh([yH yH yH-3],[0 rv rv],u,pv,H.xI,0,n);
            H.vI = surf(ax,X,Y,Z,'FaceColor',[0.6 0.6 0.6],'EdgeColor','none','FaceLighting','gouraud');
            [X,Y,Z] = tubeMesh([yH yH yH-3],[0 rv rv],u,pv,H.xE,0,n);
            H.vE = surf(ax,X,Y,Z,'FaceColor',[0.6 0.6 0.6],'EdgeColor','none','FaceLighting','gouraud');
            H.stI = plot3(ax,[H.xI H.xI],[0 0],[yH yH+55],'k','LineWidth',3);
            H.stE = plot3(ax,[H.xE H.xE],[0 0],[yH yH+55],'k','LineWidth',3);
            orientedBox(ax,u,pv,yH,yH+10,-B/2-6,B/2+6,-B/2-6,B/2+6,[0.55 0.55 0.60],0.35);
            orientedBox(ax,u,pv,yH+10,yH+32,-B/2-40,H.xI+rv+3,-rv-5,rv+5,[0.60 0.75 1.00],0.40);
            orientedBox(ax,u,pv,yH+10,yH+32,H.xE-rv-3,B/2+40,-rv-5,rv+5,[1.00 0.70 0.65],0.40);
            plot3(ax,[0 0],[0 0],[yH-3 yH+40],'Color',[0.2 0.2 0.2],'LineWidth',7);
            [xs,ys,zs] = sphere(14);
            H.xs = xs;  H.ys = ys;  H.zs = zs;
            H.flame = surf(ax,xs,ys,zs+yH-4,'FaceColor',[1 0.6 0],'FaceAlpha',0.6,'EdgeColor','none','Visible','off');
            H.qI = quiver3(ax,H.xI+rv*0.9,0,yH+62,0,0,-0.001,0,'LineWidth',3,'Color',[0 0.4 0.8],'MaxHeadSize',2);
            H.qE = quiver3(ax,H.xE+rv*0.9,0,yH+14,0,0,0.001,0,'LineWidth',3,'Color',[0.8 0.2 0.1],'MaxHeadSize',2);
            text(ax,-B/2-40,0,yH+45,'INTAKE','Color',[0 0.35 0.75],'FontWeight','bold','FontSize',11);
            text(ax, B/2+40,0,yH+45,'EXHAUST','Color',[0.75 0.2 0.1],'FontWeight','bold','FontSize',11,'HorizontalAlignment','right');
            H.mref = max(abs([app.R.mi; app.R.mo]));
            hold(ax,'off');
            set(ax,'DataAspectRatio',[1 1 1],'XLim',[-B/2-60 B/2+60],'YLim',[-B/2-45 B/2+45],'ZLim',[-a-30 yH+80], ...
                'XTick',[],'YTick',[],'ZTick',[],'Box','off','XColor','none','YColor','none','ZColor','none');
            view(ax,-38,16);
            title(ax,'3D cylinder (drag to rotate, scroll to zoom)');
            set3DInteractions(ax);
            app.H3 = H;
        end

        function frame3D(app, k)
            H = app.H3;  R = app.R;  th = R.th(k);
            a = H.a;  l = H.l;  yH = H.yH;  Rr = H.Rr;  n = H.n;  u = H.u;  pv = H.pv;
            al = th*pi/180;
            s = a*cos(al) + sqrt(l^2 - a^2*sin(al)^2);
            px = -a*sin(al);  pz = a*cos(al);
            crown = s + H.ch;
            [X,Y,Z] = tubeMesh([crown crown crown-55],[0 Rr-1 Rr-1],u,pv,0,0,n);
            set(H.pist,'XData',X,'YData',Y,'ZData',Z);
            f = min(max((R.T(k)-300)/2500,0),1);
            [X,Y,Z] = tubeMesh([crown yH],[Rr-0.5 Rr-0.5],u,pv,0,0,n);
            set(H.gas,'XData',X,'YData',Y,'ZData',Z,'FaceColor',(1-f)*[0.55 0.8 1] + f*[1 0.25 0],'FaceAlpha',0.3 + 0.5*f);
            set(H.rod,'XData',[px 0],'ZData',[pz s]);
            set(H.wrist,'ZData',s);
            set(H.web1,'XData',[0 px],'ZData',[0 pz]);
            set(H.web2,'XData',[0 px],'ZData',[0 pz]);
            set(H.pinL,'XData',[px px],'ZData',[pz pz]);
            dI = R.liftI(k)*1.4;  dE = R.liftE(k)*1.4;
            [X,Y,Z] = tubeMesh([yH-dI yH-dI yH-dI-3],[0 H.rv H.rv],u,pv,H.xI,0,n);
            set(H.vI,'XData',X,'YData',Y,'ZData',Z,'FaceColor',valve_color(dI));
            [X,Y,Z] = tubeMesh([yH-dE yH-dE yH-dE-3],[0 H.rv H.rv],u,pv,H.xE,0,n);
            set(H.vE,'XData',X,'YData',Y,'ZData',Z,'FaceColor',valve_color(dE));
            set(H.stI,'ZData',[yH-dI yH+55]);  set(H.stE,'ZData',[yH-dE yH+55]);
            thS = R.thSpark;  bd = R.burnEff;
            if th >= thS && th <= thS + bd + 12
                if th <= thS + bd
                    z = (th - thS)/bd;
                    xb = 1 - exp(-app.P.wiebeA*z^(app.P.wiebeM+1));
                    fa = 0.7;
                else
                    xb = 1;  fa = 0.7*(1 - (th - thS - bd)/12);
                end
                rf = min(0.9*Rr, 0.55*H.B*max(xb,0.06)^(1/3));
                set(H.flame,'XData',rf*H.xs,'YData',rf*H.ys,'ZData',(yH - 0.4*rf) + rf*H.zs, ...
                    'FaceAlpha',max(fa,0.05),'Visible','on');
            else
                set(H.flame,'Visible','off');
            end
            ni = max(1e-3, 28*min(1, abs(R.mi(k))/H.mref));
            ne = max(1e-3, 28*min(1, abs(R.mo(k))/H.mref));
            set(H.qI,'WData',-sign(R.mi(k)+eps)*ni);
            set(H.qE,'WData', sign(R.mo(k)+eps)*ne);
        end

        % ====================================================== 3D V8 engine
        function buildAnimV8(app)
            ax = app.axEng;  clear_ax(ax);  hold(ax,'on');
            g = app.R.geo;  B = g.bore*1e3;  a = g.a*1e3;  l = g.rod*1e3;
            hcl = g.Vc/g.Ap*1e3;  ch = 35;  yH = a + l + ch + hcl;  Rr = B/2;  n = 24;
            pitch = 112;  off = 13;  ypair = (-1.5:1:1.5)*pitch;
            order = app.P.firingOrder;
            HV = struct('a',a,'l',l,'ch',ch,'yH',yH,'Rr',Rr,'n',n,'yp',ypair);
            HV.u = cell(1,8);  HV.pv = cell(1,8);
            HV.b = zeros(1,8);  HV.yc = zeros(1,8);  HV.k = zeros(1,8);
            HV.pist = gobjects(1,8);  HV.gas = gobjects(1,8);  HV.rod = gobjects(1,8);
            HV.lbl = gobjects(1,8);   HV.big = gobjects(1,8);  HV.wr = gobjects(1,8);
            light(ax,'Position',[-1 -2 2],'Style','infinite');
            zb = l - a - 40;
            for c = 1:8
                p = ceil(c/2);
                if mod(c,2) == 1, b = pi/4;  yc = ypair(p) - off;      % odd cylinders: left bank
                else,             b = -pi/4; yc = ypair(p) + off; end  % even cylinders: right bank
                u = [-sin(b) cos(b)];  pvv = [cos(b) sin(b)];
                HV.u{c} = u;  HV.pv{c} = pvv;  HV.b(c) = b;  HV.yc(c) = yc;  HV.k(c) = find(order == c) - 1;
                [X,Y,Z] = tubeMesh([zb yH],[Rr Rr],u,pvv,0,yc,n);
                surf(ax,X,Y,Z,'FaceColor',[0.55 0.62 0.80],'FaceAlpha',0.10,'EdgeColor','none');
                [X,Y,Z] = tubeMesh([yH-hcl yH-hcl yH-hcl-55],[0 Rr-1 Rr-1],u,pvv,0,yc,n);
                HV.pist(c) = surf(ax,X,Y,Z,'FaceColor',[0.82 0.82 0.88],'EdgeColor','none', ...
                    'FaceLighting','gouraud','SpecularStrength',0.4);
                [X,Y,Z] = tubeMesh([yH-hcl yH],[Rr-0.5 Rr-0.5],u,pvv,0,yc,n);
                HV.gas(c) = surf(ax,X,Y,Z,'FaceColor',[0.6 0.8 1],'FaceAlpha',0.35,'EdgeColor','none');
                % each cylinder has its own lid (a short round cap) and spark plug
                [X,Y,Z] = tubeMesh([yH+16 yH+16 yH],[0 Rr+6 Rr+6],u,pvv,0,yc,n);
                surf(ax,X,Y,Z,'FaceColor',[0.58 0.58 0.64],'EdgeColor','none','FaceLighting','gouraud','SpecularStrength',0.3);
                [X,Y,Z] = tubeMesh([yH+26 yH+26 yH+16],[0 Rr*0.40 Rr*0.40],u,pvv,0,yc,n);
                surf(ax,X,Y,Z,'FaceColor',[0.45 0.45 0.52],'EdgeColor','none','FaceLighting','gouraud');
                p1 = (yH+26)*u;  p2 = (yH+46)*u;
                plot3(ax,[p1(1) p2(1)],[yc yc],[p1(2) p2(2)],'Color',[0.15 0.15 0.15],'LineWidth',5);
                % connecting rod with a big-end ring on the crank pin and a small-end ring in the piston
                HV.rod(c) = plot3(ax,[0 0],[yc yc],[0 0],'Color',[0.20 0.45 0.75],'LineWidth',7);
                HV.big(c) = plot3(ax,0,yc,0,'o','MarkerSize',12,'MarkerFaceColor',[0.95 0.80 0.15], ...
                    'MarkerEdgeColor','k','LineWidth',1.2);
                HV.wr(c)  = plot3(ax,0,yc,0,'o','MarkerSize',7,'MarkerFaceColor',[0.95 0.80 0.15],'MarkerEdgeColor','k');
                lp = (yH + 64)*u;
                HV.lbl(c) = text(ax,lp(1),yc,lp(2),sprintf('%d',c),'FontWeight','bold','FontSize',16, ...
                    'HorizontalAlignment','center','Color',[0.3 0.3 0.3]);
            end
            % crankshaft: main journal, webs and one solid crank pin per pair of cylinders
            yf = ypair(4) + 105;  Rf = 95;
            [X,Y,Z] = yTubeMesh(0,0,12,ypair(1)-85,yf,20);
            surf(ax,X,Y,Z,'FaceColor',[0.40 0.40 0.45],'EdgeColor','none','FaceLighting','gouraud');
            HV.web1 = gobjects(1,4);  HV.web2 = gobjects(1,4);  HV.pinS = gobjects(1,4);
            for p = 1:4
                yp = ypair(p);
                HV.web1(p) = plot3(ax,[0 0],[yp-30 yp-30],[0 0],'Color',[0.22 0.22 0.27],'LineWidth',14);
                HV.web2(p) = plot3(ax,[0 0],[yp+30 yp+30],[0 0],'Color',[0.22 0.22 0.27],'LineWidth',14);
                [X,Y,Z] = yTubeMesh(0,a,11,yp-30,yp+30,16);
                HV.pinS(p) = surf(ax,X,Y,Z,'FaceColor',[0.95 0.80 0.15],'EdgeColor','none','FaceLighting','gouraud');
            end
            phi = linspace(0,2*pi,48);
            Xf = [zeros(1,48); Rf*cos(phi); Rf*cos(phi)];
            Zf = [zeros(1,48); Rf*sin(phi); Rf*sin(phi)];
            Yf = [yf*ones(1,48); yf*ones(1,48); (yf-14)*ones(1,48)];
            surf(ax,Xf,Yf,Zf,'FaceColor',[0.70 0.70 0.75],'FaceAlpha',0.5,'EdgeColor','none','FaceLighting','gouraud');
            HV.fly = plot3(ax,[0 0],[yf yf],[0 0],'Color',[0.8 0.1 0.1],'LineWidth',4);
            HV.Rf = Rf;
            hold(ax,'off');
            ext = 0.7071*(yH + 70) + 0.7071*(Rr + 8) + 5;
            set(ax,'DataAspectRatio',[1 1 1],'XLim',[-ext ext],'YLim',[ypair(1)-95 yf+15], ...
                'ZLim',[-Rf-8 0.7071*(yH+70)+0.7071*(Rr+6)+5], ...
                'XTick',[],'YTick',[],'ZTick',[],'Box','off','XColor','none','YColor','none','ZColor','none');
            view(ax,-40,22);
            title(ax,{'5.7 L V8 - firing order 1-8-4-3-6-5-7-2 (drag to rotate)', ...
                'Number color: blue intake | green compression | red power | grey exhaust'},'FontSize',10);
            set3DInteractions(ax);
            app.HV = HV;
        end

        function frameV8(app, k)
            HV = app.HV;  R = app.R;  th = R.th(k);  dth = app.P.dth;
            a = HV.a;  l = HV.l;  ch = HV.ch;  yH = HV.yH;  Rr = HV.Rr;  n = HV.n;
            nS = numel(R.th) - 1;
            psi = zeros(1,8);
            for c = 1:8
                thc = mod(th - 90*HV.k(c), 720);          % this cylinder's own cycle angle
                alc = mod(thc, 360)*pi/180;
                s = a*cos(alc) + sqrt(l^2 - a^2*sin(alc)^2);
                crown = s + ch;
                u = HV.u{c};  pvv = HV.pv{c};  yc = HV.yc(c);
                [X,Y,Z] = tubeMesh([crown crown crown-55],[0 Rr-1 Rr-1],u,pvv,0,yc,n);
                set(HV.pist(c),'XData',X,'YData',Y,'ZData',Z);
                [X,Y,Z] = tubeMesh([crown yH],[Rr-0.5 Rr-0.5],u,pvv,0,yc,n);
                idx = min(nS, floor(thc/dth + 1e-9) + 1);
                f = min(max((R.T(idx)-300)/2500,0),1);
                set(HV.gas(c),'XData',X,'YData',Y,'ZData',Z,'FaceColor',(1-f)*[0.55 0.8 1] + f*[1 0.25 0],'FaceAlpha',0.25 + 0.5*f);
                ps = alc + HV.b(c);                        % crank-pin angle in the engine frame
                psi(c) = ps;
                pinx = -a*sin(ps);  pinz = a*cos(ps);
                set(HV.rod(c),'XData',[pinx s*u(1)],'ZData',[pinz s*u(2)]);
                set(HV.big(c),'XData',pinx,'ZData',pinz);
                set(HV.wr(c),'XData',s*u(1),'ZData',s*u(2));
                set(HV.lbl(c),'Color',stageColor(char(R.stage(idx))));
            end
            for p = 1:4
                ps = psi(2*p-1);  px = -a*sin(ps);  pz = a*cos(ps);  yp = HV.yp(p);
                set(HV.web1(p),'XData',[0 px],'ZData',[0 pz]);
                set(HV.web2(p),'XData',[0 px],'ZData',[0 pz]);
                [X,Y,Z] = yTubeMesh(px,pz,11,yp-30,yp+30,16);
                set(HV.pinS(p),'XData',X,'YData',Y,'ZData',Z);
            end
            set(HV.fly,'XData',[0 -HV.Rf*sin(psi(1))],'ZData',[0 HV.Rf*cos(psi(1))]);
        end

        % ======================================================= missions
        function onMissionSelectText(app)
            M = missionList();  i = app.lbMission.Value;
            if M(i).hot, w = '42 C hot day'; else, w = '25 C'; end
            app.txtBrief.Value = {['MISSION ' M(i).name]; sprintf('Locked: %d rpm, %s', M(i).rpm, w); M(i).brief};
        end

        function onMission(app)
            app.onMissionSelectText();
            app.LastTouched = '';
            app.runModel();
        end

        function [pass, isB, vals, stars] = evalMission(app)
            M = missionList();  i = app.lbMission.Value;  crit = M(i).crit;
            n = size(crit,1);  pass = false(n,1);  isB = false(n,1);  vals = zeros(n,1);
            for r = 1:n
                vals(r) = crit{r,4}(app.R, app.P);
                pass(r) = logical(crit{r,5}(vals(r)));
                isB(r) = crit{r,6};
            end
            stars = 0;
            if all(pass(~isB)), stars = min(3, 1 + sum(pass(isB))); end
        end

        function updateMission(app)
            M = missionList();  i = app.lbMission.Value;  crit = M(i).crit;
            [pass, isB, vals, stars] = app.evalMission();
            n = size(crit,1);  data = cell(n,4);
            for r = 1:n
                tag = 'Must';  if isB(r), tag = 'Bonus'; end
                st = 'FAIL';  if pass(r), st = 'PASS'; end
                data(r,:) = {sprintf('[%s] %s',tag,crit{r,1}), crit{r,2}, sprintf(crit{r,3},vals(r)), st};
            end
            app.tblMission.Data = data;
            try
                removeStyle(app.tblMission);
                for r = 1:n
                    if pass(r), c = [0.80 0.95 0.80]; else, c = [0.98 0.86 0.86]; end
                    addStyle(app.tblMission, uistyle('BackgroundColor',c), 'row', r);
                end
            catch
            end
            app.MissionStars = stars;
            iM = find(~pass & ~isB, 1);
            if ~isempty(iM)
                app.lblHint.Text = ['NEXT STEP: ' hintFor(crit{iM,7}, vals(iM))];
            else
                iB = find(~pass & isB, 1);
                if ~isempty(iB)
                    app.lblHint.Text = ['BONUS IDEA: ' hintFor(crit{iB,7}, vals(iB))];
                else
                    app.lblHint.Text = 'Every goal is met. Submit your design!';
                end
            end
            if stars == 0
                app.lblStars.Text = 'Pass every [Must] line to earn stars';
            else
                app.lblStars.Text = sprintf('%s  %d of 3 stars - submit to keep them', starString(stars), stars);
            end
        end

        function onSubmit(app)
            [pass, isB, ~, stars] = app.evalMission();
            M = missionList();  i = app.lbMission.Value;  crit = M(i).crit;
            if stars >= 1
                app.Stars(i) = max(app.Stars(i), stars);
                app.refreshMissionList();
                app.updateTrophy();
                uialert(app.Fig, sprintf('Design accepted: %s (%d of 3 stars).', starString(stars), stars), ...
                    'Mission complete', 'Icon', 'success');
            else
                failing = crit(~pass & ~isB, 1);
                uialert(app.Fig, ['Still failing: ' strjoin(failing', '; ')], 'Not yet', 'Icon', 'warning');
            end
        end

        function refreshMissionList(app)
            M = missionList();  v = app.lbMission.Value;
            app.lbMission.Items = missionTitles(M, app.Stars);
            app.lbMission.Value = v;
        end

        function updateTrophy(app)
            ax = app.axTrophy;  clear_ax(ax);  hold(ax,'on');
            M = missionList();  n = numel(M);
            light(ax,'Position',[-1 -2 2],'Style','infinite');
            orientedBox(ax,[0 1],[1 0],-0.25,0,0.2,n+0.8,-0.7,0.7,[0.65 0.65 0.70],0.9);
            for i = 1:n
                st = app.Stars(i);  h = max(st, 0.15);
                if st >= 3, col = [1.0 0.82 0.15]; elseif st >= 1, col = [0.95 0.72 0.30]; else, col = [0.78 0.78 0.82]; end
                orientedBox(ax,[0 1],[1 0],0,h,i-0.32,i+0.32,-0.32,0.32,col,1);
                text(ax,i,-0.9,-0.1,sprintf('M%d',i),'HorizontalAlignment','center','FontWeight','bold','FontSize',11);
                if st > 0
                    text(ax,i,0,h+0.35,starString(st),'HorizontalAlignment','center','Color',[0.85 0.6 0],'FontSize',12);
                end
            end
            hold(ax,'off');
            set(ax,'DataAspectRatio',[1 1 1],'XLim',[0 n+1],'YLim',[-1.2 1.2],'ZLim',[-0.6 3.8], ...
                'XTick',[],'YTick',[],'ZTick',[],'Box','off','XColor','none','YColor','none','ZColor','none');
            view(ax,-28,22);
            ax.Color = [0.96 0.96 0.97];
            title(ax,'Trophy shelf (this session)');
        end

        % ========================================================== arena
        function onObjective(app)
            app.LastTouched = '';
            app.runModel();
        end

        function st = stockFor(app, obj)
            if isfield(app.Stock, obj), st = app.Stock.(obj); return; end
            L = objLocks(obj);  P0 = engine_defaults();
            P0.rpm = L.rpm;  P0.Tamb = 298.15 + 17*L.hot;  P0.Tin = P0.Tamb + 12;
            R0 = engine_model(P0);
            st = engine_score(R0, P0, obj);
            app.Stock.(obj) = st;
        end

        function updateArena(app)
            if ~strcmp(app.Mode, 'arena'), return; end
            obj = app.ddObj.Value;  S2 = app.S;
            app.gaugeArena.Value = S2.total;
            app.txtLocks.Value = arenaInfo(obj);
            ax = app.axArena;  clear_ax(ax);  v = S2.sub;  col = zeros(4,3);
            for i = 1:4
                if v(i) >= 70, col(i,:) = [0.3 0.7 0.3];
                elseif v(i) >= 40, col(i,:) = [0.95 0.75 0.2];
                else, col(i,:) = [0.85 0.25 0.2]; end
            end
            bh = barh(ax,1:4,v);  bh.FaceColor = 'flat';  bh.CData = col;
            lab = cell(1,4);
            for i = 1:4, lab{i} = sprintf('%s (%.0f%%)', S2.labels{i}, 100*S2.weights(i)); end
            ax.YTick = 1:4;  ax.YTickLabel = lab;  ax.YDir = 'reverse';  xlim(ax,[0 112]);
            for i = 1:4, text(ax,v(i)+2,i,sprintf('%.0f',v(i)),'FontWeight','bold'); end
            title(ax,sprintf('SCORE  %.0f / 100   Grade %s', S2.total, S2.grade));
            L = {};
            if ~isempty(S2.flags), L{end+1} = ['FAULT: ' strjoin(S2.flags, ', ') ' (score reduced)']; end
            L{end+1} = ['Tip: ' S2.tips{1}];
            app.txtTips.Value = L;
            st = app.stockFor(obj);
            if S2.total > st.total
                app.lblStock.Text = sprintf('Stock engine: %.0f. You are %.0f points ahead.', st.total, S2.total - st.total);
            else
                app.lblStock.Text = sprintf('Stock engine: %.0f. Can you beat it?', st.total);
            end
            best = 0;
            if ~isempty(app.Board)
                sel = strcmp({app.Board.obj}, obj);
                if any(sel), best = max([app.Board(sel).score]); end
            end
            if best > 0, app.lblBest.Text = sprintf('Best this session: %.0f', best);
            else, app.lblBest.Text = 'No locked-in design yet.'; end
        end

        function onLock(app)
            if ~strcmp(app.Mode, 'arena'), return; end
            obj = app.ddObj.Value;  S2 = app.S;
            ix = find(strcmp(app.ddObj.ItemsData, obj), 1);
            e = struct('obj',obj,'objName',app.ddObj.Items{ix},'score',S2.total,'grade',S2.grade, ...
                'hp',app.R.Pb8*1.341,'build',settings_text(app.P));
            if isempty(app.Board), app.Board = e; else, app.Board(end+1) = e; end
            [~, o] = sort([app.Board.score], 'descend');
            app.Board = app.Board(o);
            n = min(10, numel(app.Board));  d = cell(n,5);
            for i = 1:n
                b = app.Board(i);
                d(i,:) = {b.objName, sprintf('%.0f',b.score), b.grade, sprintf('%.0f',b.hp), b.build};
            end
            app.tblBoard.Data = d;
            app.updateArena();
            uialert(app.Fig, sprintf('Locked in: score %.0f (grade %s).', S2.total, S2.grade), ...
                'Design recorded', 'Icon', 'success');
        end

        % =========================================================== dyno
        function onDynoView(app)
            if strcmp(app.ddDyno.Value, 'map') && isempty(app.MapData)
                app.onMap();
            else
                app.drawDyno();
            end
        end

        function onPin(app)
            if isempty(app.Dyno.cur), return; end
            app.Dyno.pin = app.Dyno.cur;
            app.drawDyno();
        end

        function onClearPin(app)
            app.Dyno.pin = [];
            app.drawDyno();
        end

        function updateDyno(app)
            if ~strcmp(app.Mode, 'dyno'), return; end
            app.lblStatus.Text = 'Running dyno sweep...';  drawnow limitrate;
            t0 = tic;
            try
                if isempty(app.Dyno.stock) || abs(app.Dyno.stock.amb - app.P.Tamb) > 0.5
                    P0 = engine_defaults();  P0.Tamb = app.P.Tamb;  P0.Tin = app.P.Tin;
                    app.Dyno.stock = struct('D',engine_sweep(P0),'amb',app.P.Tamb);
                end
                app.Dyno.cur = struct('D',engine_sweep(app.P),'amb',app.P.Tamb);
                app.drawDyno();
                app.lblStatus.Text = sprintf('Dyno sweep done in %.1f s.', toc(t0));
            catch ME
                app.lblStatus.Text = ['Dyno error: ' ME.message];
            end
        end

        function onMap(app)
            dlg = uiprogressdlg(app.Fig,'Title','Building tuning map','Message','Running the engine model for each point...','Value',0);
            try
                M = engine_map(app.P, [], [], @(f) set(dlg,'Value',f));
                M.sig = mapSig(app.P);
                app.MapData = M;
            catch ME
                uialert(app.Fig, ME.message, 'Map error');
            end
            close(dlg);
            app.drawDyno();
        end

        function drawDyno(app)
            v = app.ddDyno.Value;
            isMap = strcmp(v, 'map');
            app.pnlMap.Visible = onoff(isMap);  app.pnlDyno.Visible = onoff(~isMap);
            app.btnMap.Visible = onoff(isMap);  app.lblMap.Visible = onoff(isMap);
            app.updateDynoTable();
            if isMap, app.drawMap(); return; end
            ax = app.axDyno;  clear_ax(ax);  hold(ax,'on');
            slots = {'stock','cur','pin'};
            names = {'Stock engine','Your build','Pinned build'};
            col = [0.55 0.55 0.55; 0.10 0.35 0.90; 0.95 0.50 0.10];
            have = false;
            for s = 1:3
                e = app.Dyno.(slots{s});
                if isempty(e), continue; end
                D = e.D;  have = true;
                ls = '-';  if s == 1, ls = '--'; end
                switch v
                    case 'power'
                        h1 = plot(ax,D.rpm,D.torque,ls,'Color',col(s,:),'LineWidth',2.5,'DisplayName',[names{s} ' torque (lb-ft)']);
                        h2 = plot(ax,D.rpm,D.hp,':','Color',col(s,:),'LineWidth',3,'DisplayName',[names{s} ' power (hp)']);
                        tips = {'Speed (rpm)', D.rpm; 'Torque (lb-ft)', D.torque; 'Power (hp)', D.hp; 'Knock index', D.KI};
                        setTips(h1, tips);  setTips(h2, tips);
                    case 'bsfc'
                        h1 = plot(ax,D.rpm,D.bsfc,ls,'Color',col(s,:),'LineWidth',2.5,'DisplayName',names{s});
                        setTips(h1, {'Speed (rpm)', D.rpm; 'Fuel use (g/kWh)', D.bsfc});
                    case 'knock'
                        h1 = plot(ax,D.rpm,D.KI,ls,'Color',col(s,:),'LineWidth',2.5,'DisplayName',names{s});
                        setTips(h1, {'Speed (rpm)', D.rpm; 'Knock index', D.KI});
                    case 'cool'
                        h1 = plot(ax,D.rpm,D.Tcool-273.15,ls,'Color',col(s,:),'LineWidth',2.5,'DisplayName',names{s});
                        setTips(h1, {'Speed (rpm)', D.rpm; 'Coolant (C)', D.Tcool-273.15});
                end
            end
            switch v
                case 'knock', yline(ax,1,'r--','knock');
                case 'cool',  yline(ax,115,'r--','overheat');
            end
            hold(ax,'off');
            if have, legend(ax,'Location','best','FontSize',9,'NumColumns',2); end
            xlabel(ax,'Engine speed (rpm)');  grid(ax,'on');
            switch v
                case 'power', ylabel(ax,'Torque (lb-ft) and power (hp)');  title(ax,'Dyno pull (solid = torque, dotted = power)');
                case 'bsfc',  ylabel(ax,'Fuel use (g/kWh) - lower is better');  title(ax,'Fuel economy');
                case 'knock', ylabel(ax,'Knock index');  title(ax,'Knock margin (stay below the red line)');
                case 'cool',  ylabel(ax,'Coolant temperature (C)');  title(ax,'Cooling (stay below the red line)');
            end
        end

        function updateDynoTable(app)
            slots = {'stock','cur','pin'};
            names = {'Stock engine','Your build','Pinned build'};
            rows = {};
            for s = 1:3
                e = app.Dyno.(slots{s});
                if isempty(e), continue; end
                D = e.D;
                [pt, it] = max(D.torque);  [ph, ih] = max(D.hp);
                kr = D.rpm(D.KI >= 1);
                if isempty(kr), ks = 'no knock'; else, ks = sprintf('%d-%d rpm', min(kr), max(kr)); end
                rows(end+1,:) = {names{s}, sprintf('%.0f lb-ft @ %d rpm',pt,D.rpm(it)), ...
                    sprintf('%.0f hp @ %d rpm',ph,D.rpm(ih)), sprintf('%.0f g/kWh',min(D.bsfc)), ks}; %#ok<AGROW>
            end
            if isempty(rows), app.tblDyno.Data = {}; else, app.tblDyno.Data = rows; end
        end

        function drawMap(app)
            ax = app.axMap;  clear_ax(ax);  M = app.MapData;
            if isempty(M)
                app.lblMap.Text = 'Press "Generate map" to build the tuning map.';
                return;
            end
            hold(ax,'on');
            surf(ax,M.rpm,M.spark,M.hp,M.KI,'FaceColor','interp','EdgeColor',[0.45 0.45 0.45]);
            colormap(ax, knockMap());
            try, clim(ax,[0 1.2]); catch, caxis(ax,[0 1.2]); end
            try
                cb = colorbar(ax);  cb.Label.String = 'Knock index (red = knock)';
            catch
            end
            P = app.P;
            if P.rpm >= M.rpm(1) && P.rpm <= M.rpm(end) && P.spark >= M.spark(1) && P.spark <= M.spark(end)
                plot3(ax,P.rpm,P.spark,app.R.Pb8*1.341,'o','MarkerSize',12,'MarkerFaceColor','y', ...
                    'MarkerEdgeColor','k','LineWidth',1.5);
            end
            hold(ax,'off');
            view(ax,-42,28);  grid(ax,'on');
            xlabel(ax,'Engine speed (rpm)');  ylabel(ax,'Spark advance (deg)');  zlabel(ax,'Power (hp)');
            title(ax,'Tuning map: height = power, color = knock risk (drag to rotate)');
            set3DInteractions(ax);
            if strcmp(M.sig, mapSig(app.P))
                app.lblMap.Text = 'Map matches your build. Yellow dot = your engine.';
            else
                app.lblMap.Text = 'Your build changed - press Generate map to refresh.';
            end
        end
    end
end

% =========================================================================
%  Local functions
% =========================================================================
function s = ctrlSpec()
s = struct('name',   {'rpm','thr','spark','afr','cr'}, ...
           'lims',   {[800 6500],[0 100],[0 45],[11 18],[8 11.5]}, ...
           'default',{3000,100,30,14.7,9.4});
end

function t = togSpec()
t = struct('name',  {'cam','rad','hot'}, ...
           'label', {'Performance cam (+25% valve lift)','Big radiator (+40% cooling)','Hot day (42 C / 108 F)'});
end

function t = ctrlLabel(nm, v)
switch nm
    case 'rpm',   t = sprintf('Engine speed: %.0f rpm', v);
    case 'thr',   t = sprintf('Throttle: %.0f %%', v);
    case 'spark', t = sprintf('Spark advance: %.0f deg before TDC', v);
    case 'afr',   t = sprintf('Air/fuel mixture: %.1f : 1', v);
    case 'cr',    t = sprintf('Compression ratio: %.1f : 1', v);
    otherwise,    t = nm;
end
end

function t = valStr(nm, v)
switch nm
    case 'rpm',   t = sprintf('%.0f rpm', v);
    case 'thr',   t = sprintf('%.0f %%', v);
    case 'spark', t = sprintf('%.0f deg', v);
    case 'afr',   t = sprintf('%.1f', v);
    case 'cr',    t = sprintf('%.1f:1', v);
    otherwise,    if v > 0.5, t = 'ON'; else, t = 'OFF'; end
end
end

function L = ctrlHelpLines(nm)
h = ctrlHelp(nm);
L = {upper(h.title); h.what; ['+ ' h.more]; ['- ' h.less]};
end

function h = ctrlHelp(nm)
switch nm
    case 'rpm'
        h.title = 'Engine speed';
        h.what  = 'How fast the crankshaft spins.';
        h.more  = 'More power strokes per second, but the cylinders fill less well and run hotter.';
        h.less  = 'Easier breathing, but fewer power strokes and more knock risk.';
    case 'thr'
        h.title = 'Throttle';
        h.what  = 'How far the throttle is open, which sets how much air gets in.';
        h.more  = 'More torque and pressure, and more knock risk.';
        h.less  = 'Less torque, and energy is wasted pulling air past the throttle.';
    case 'spark'
        h.title = 'Spark advance';
        h.what  = 'When the spark fires, in degrees before top dead centre.';
        h.more  = 'Higher pressure and knock risk. Best torque is near 20-25 degrees.';
        h.less  = 'Less knock, but less torque and a hotter exhaust.';
    case 'afr'
        h.title = 'Air/fuel mixture';
        h.what  = 'Air per unit of fuel. 14.7 is chemically exact.';
        h.more  = 'Leaner: less power, and very lean mixtures misfire.';
        h.less  = 'Richer: slightly more power near 13, but wastes fuel.';
    case 'cr'
        h.title = 'Compression ratio';
        h.what  = 'How hard the piston squeezes the mixture.';
        h.more  = 'More efficiency and torque, but much more knock risk.';
        h.less  = 'Safer, but less efficient.';
    case 'cam'
        h.title = 'Performance cam';
        h.what  = 'A hotter camshaft lifts the valves 25% higher.';
        h.more  = 'ON: better breathing, so more power at high rpm.';
        h.less  = 'OFF: stock breathing.';
    case 'rad'
        h.title = 'Big radiator';
        h.what  = 'A larger radiator rejects 40% more heat.';
        h.more  = 'ON: coolant stays cooler at high load or on hot days.';
        h.less  = 'OFF: stock cooling.';
    case 'hot'
        h.title = 'Hot day';
        h.what  = 'Outside air is 42 C (108 F) instead of 25 C.';
        h.more  = 'ON: thinner air, more knock risk, hotter coolant.';
        h.less  = 'OFF: a mild 25 C day.';
    otherwise
        h.title = nm;  h.what = '';  h.more = '';  h.less = '';
end
end

function M = missionList()
% Each goal row: label, target text, format, value function, pass test, isBonus, hint (text or function of value)
M(1).name = '1. Cruise control';
M(1).rpm = 2000;  M(1).hot = 0;
M(1).brief = 'Highway cruising: use as little fuel as possible while making about 3 bar of load. Start with: throttle 25 %, spark 22.';
M(1).crit = {
    'Load (BMEP)',     '2.5 to 3.5 bar', '%.2f bar',   @(R,P) R.bmep, @(v) v >= 2.5 && v <= 3.5, false, @(v) pickTxt(v > 3.5,'Too much load: close the throttle a little.','Not enough load: open the throttle a little.');
    'Fuel use (BSFC)', '<= 345 g/kWh',   '%.0f g/kWh', @(R,P) R.bsfc, @(v) v <= 345, false, 'Fuel use is high: set the spark near 22 degrees and keep the mixture near 14.7.';
    'Knock index',     '<= 0.80',        '%.2f',       @(R,P) R.KI,   @(v) v <= 0.80, false, 'Knock: reduce the spark advance.';
    'Fuel use (BSFC)', '<= 325 g/kWh',   '%.0f g/kWh', @(R,P) R.bsfc, @(v) v <= 325, true,  'a slightly more open throttle (about 25 %) with the spark near 22 saves fuel.';
    'Peak pressure',   '<= 28 bar',      '%.1f bar',   @(R,P) R.pmax, @(v) v <= 28, true,   'keep the spark below 25 degrees.'};

M(2).name = '2. Pump-gas torque';
M(2).rpm = 3500;  M(2).hot = 0;
M(2).brief = 'Make strong torque on pump fuel without knocking. Start with: throttle 100 %, mixture 13, spark 25.';
M(2).crit = {
    'Load (BMEP)',         '>= 9.6 bar',   '%.2f bar',   @(R,P) R.bmep,  @(v) v >= 9.6, false, 'Not enough torque: open the throttle fully and try a richer mixture (about 13).';
    'Knock index',         '<= 0.90',      '%.2f',       @(R,P) R.KI,    @(v) v <= 0.90, false, 'Knock: reduce the spark advance or the compression ratio.';
    'Peak pressure',       '<= 75 bar',    '%.1f bar',   @(R,P) R.pmax,  @(v) v <= 75, false,   'Pressure is high: reduce the spark advance.';
    'Coolant temperature', '<= 370 K',     '%.0f K',     @(R,P) R.Tcool, @(v) v <= 370, true,   'tick Big radiator.';
    'Fuel use (BSFC)',     '<= 270 g/kWh', '%.0f g/kWh', @(R,P) R.bsfc,  @(v) v <= 270, true,   'raise the compression ratio to about 10 and keep the mixture near 13-14.'};

M(3).name = '3. High-rpm power run';
M(3).rpm = 5000;  M(3).hot = 0;
M(3).brief = 'Reach 205 kW (275 hp) at 5000 rpm without overheating or knocking. Start with: Performance cam, mixture 13, spark 25.';
M(3).crit = {
    'Power',                '>= 205 kW',    '%.0f kW',    @(R,P) R.Pb8,   @(v) v >= 205, false, 'Need more power: tick Performance cam and try a richer mixture (about 13).';
    'Coolant temperature',  '<= 388 K',     '%.0f K',     @(R,P) R.Tcool, @(v) v <= 388, false, 'Running hot: tick Big radiator, or set the spark to about 25.';
    'Knock index',          '<= 0.90',      '%.2f',       @(R,P) R.KI,    @(v) v <= 0.90, false, 'Knock: reduce the spark advance.';
    'Power',                '>= 215 kW',    '%.0f kW',    @(R,P) R.Pb8,   @(v) v >= 215, true,   'raise the compression ratio to about 10.';
    'Fuel use (BSFC)',      '<= 290 g/kWh', '%.0f g/kWh', @(R,P) R.bsfc,  @(v) v <= 290, true,   'spark near 25 and compression near 10 save fuel.'};

M(4).name = '4. Hot-day survivor';
M(4).rpm = 5000;  M(4).hot = 1;
M(4).brief = 'It is 42 C outside. Hold 185 kW at 5000 rpm without overheating. Start with: Big radiator and Performance cam.';
M(4).crit = {
    'Power',                    '>= 185 kW',  '%.0f kW',  @(R,P) R.Pb8,   @(v) v >= 185, false, 'Need more power: tick Performance cam.';
    'Coolant temperature',      '<= 385 K',   '%.0f K',   @(R,P) R.Tcool, @(v) v <= 385, false, 'Overheating: tick Big radiator.';
    'Exhaust gas temperature',  '<= 1170 K',  '%.0f K',   @(R,P) R.Texh,  @(v) v <= 1170, false, 'Exhaust is too hot: set the spark near 25 and the mixture near 14.7.';
    'Knock index',              '<= 0.90',    '%.2f',     @(R,P) R.KI,    @(v) v <= 0.90, false, 'Knock: reduce the spark advance.';
    'Coolant temperature',      '<= 378 K',   '%.0f K',   @(R,P) R.Tcool, @(v) v <= 378, true,  'tick Big radiator.';
    'Power',                    '>= 198 kW',  '%.0f kW',  @(R,P) R.Pb8,   @(v) v >= 198, true,  'a richer mixture (about 13) with the spark near 25 adds power.'};

M(5).name = '5. Lug it without knocking';
M(5).rpm = 1500;  M(5).hot = 0;
M(5).brief = 'Floor it at only 1500 rpm without knocking (low rpm knocks easily). Start with: throttle 100 %, spark 18.';
M(5).crit = {
    'Throttle opening', '>= 90 %',      '%.0f %%',    @(R,P) (P.MAP/1e3-25)/0.76, @(v) v >= 90, false, 'Open the throttle almost fully.';
    'Load (BMEP)',      '>= 10.0 bar',  '%.2f bar',   @(R,P) R.bmep,  @(v) v >= 10.0, false, 'Not enough torque: open the throttle fully.';
    'Knock index',      '<= 0.85',      '%.2f',       @(R,P) R.KI,    @(v) v <= 0.85, false,  'Knock: reduce the spark advance to about 18 degrees.';
    'Fuel use (BSFC)',  '<= 232 g/kWh', '%.0f g/kWh', @(R,P) R.bsfc,  @(v) v <= 232, true,   'a spark of 16-20 degrees gives the best fuel use.';
    'Peak pressure',    '<= 55 bar',    '%.1f bar',   @(R,P) R.pmax,  @(v) v <= 55, true,    'use a spark below 19 degrees.'};
end

function s = pickTxt(c, a, b)
if c, s = a; else, s = b; end
end

function s = hintFor(h, v)
if isa(h, 'function_handle'), s = h(v); else, s = h; end
end

function t = missionTitles(M, stars)
t = cell(1, numel(M));
for i = 1:numel(M)
    t{i} = sprintf('%s   %s', starString(stars(i)), M(i).name);
end
end

function s = starString(n)
s = [repmat(char(9733), 1, n), repmat(char(9734), 1, 3-n)];
end

function L = objLocks(obj)
switch obj
    case 'power',    L = struct('rpm',5500,'hot',0);
    case 'economy',  L = struct('rpm',2200,'hot',0);
    case 'survivor', L = struct('rpm',4500,'hot',1);
    otherwise,       L = struct('rpm',3500,'hot',0);
end
end

function L = arenaInfo(obj)
lk = objLocks(obj);
if lk.hot, w = '42 C hot day'; else, w = '25 C'; end
L = {sprintf('Locked: %d rpm, %s.', lk.rpm, w)};
switch obj
    case 'power',    L{end+1} = 'Goal: the most horsepower that survives.';
    case 'economy',  L{end+1} = 'Goal: best efficiency while still delivering 4 bar BMEP.';
    case 'survivor', L{end+1} = 'Goal: strong power on a hot day without overheating.';
    otherwise,       L{end+1} = 'Goal: a well-rounded build.';
end
L{end+1} = 'Knock, overheating or over-pressure cut your score by 30-40%.';
end

function L = guideText(P)
L = { ...
 'HOW TO PLAY', ...
 '  Build your engine on the left: five sliders and three upgrades. Every tab tests that same engine.', ...
 '  Workshop: watch the cycle in 2D, 3D or on the full V8. Press Play, or step through it. Hover a graph for explanations.', ...
 '  Missions: five goals with live pass/fail. Pass every [Must] line to earn stars; bonuses earn more.', ...
 '  Challenge Arena: pick an objective, beat the stock engine, then lock in your design.', ...
 '  Dyno Room: see power and torque from 1000 to 6000 rpm, pin a build to compare, or explore the 3D tuning map.', ...
 '  In Missions and the Arena the engine speed and hot-day setting are fixed by the scenario. Nothing is saved between sessions.', ...
 '', ...
 'THE ENGINE SCORE (from physical limits, never arbitrary points)', ...
 '  Performance: brake power vs a reference.   Efficiency: brake thermal efficiency, 15% = 0 and 32% = 100.', ...
 '  Thermal: worst of coolant (368 K = 100, 395 K = 0) and exhaust gas (1100 K = 100, 1200 K = 0).', ...
 '  Safety: worst of knock index (0.7 = 100, 1.0 = 0) and peak pressure (75 bar = 100, 100 bar = 0).', ...
 '  Knock, overheating or over-pressure multiply the total by 0.6-0.7.', ...
 '', ...
 'WHERE THE DATA COMES FROM', ...
 sprintf('  From the supplied 5.7 L L31 service manual (pp. 6-4, 6-5): bore %.2f mm, stroke %.2f mm, compression %.1f:1,', P.bore*1e3, P.stroke*1e3, P.CR), ...
 sprintf('  firing order %s, cam lobe lift and 1.5:1 rocker ratio (valve lift %.1f / %.1f mm).', num2str(P.firingOrder), P.Li*1e3, P.Le*1e3), ...
 '  Assumed (not in the manual): rod length, valve diameters, cam timing, and the flow, heat, combustion and cooling parameters.', ...
 '  The manual is for the L31; its bore, stroke and firing order match the 1989 350 TPI, but other details differ.', ...
 '', ...
 'MODEL LIMITS', ...
 '  One ideal-gas cylinder with RK4 time stepping; mass and energy balances are checked (see Key numbers).', ...
 '  No intake or exhaust tuning waves, so torque peaks at lower rpm than a real engine.', ...
 '  Knock, coolant and exhaust temperatures are engineering estimates, not measurements.'};
end

function styleAxes(ax)
ax.FontSize = 10;  ax.Box = 'on';  ax.Color = 'w';
ax.XGrid = 'on';  ax.YGrid = 'on';  ax.GridAlpha = 0.18;
ax.TitleFontWeight = 'bold';
end

function setInteractions(ax)
% Hover data-tips, zoom and pan (R2019b+); silently ignored otherwise.
try
    ax.Interactions = [dataTipInteraction, zoomInteraction, panInteraction];
catch
end
end

function set3DInteractions(ax)
% Drag to rotate, scroll to zoom (R2019b+); silently ignored otherwise.
try
    ax.Interactions = [rotateInteraction, zoomInteraction];
catch
end
end

function setTips(h, rows)
% Replace the default data-tip with explanatory rows. rows = {label, values; ...}
try
    dt = h.DataTipTemplate;
    for i = 1:size(rows,1)
        r = dataTipTextRow(rows{i,1}, rows{i,2});
        if i == 1, dt.DataTipRows = r; else, dt.DataTipRows(end+1) = r; end
    end
catch
end
end

function rows = tipRows(R, idx)
rowv = @(v) reshape(v, 1, []);
rows = {'Crank angle (deg)',  rowv(R.th(idx)); ...
        'Stage',              rowv(R.stage(idx)); ...
        'What is happening',  rowv(R.blurb(idx)); ...
        'Pressure (bar)',     rowv(R.p(idx)/1e5); ...
        'Temperature (K)',    rowv(R.T(idx)); ...
        'Gas mass (g)',       rowv(R.m(idx)*1e3); ...
        'Intake flow (g/s)',  rowv(R.mi(idx)*1e3); ...
        'Exhaust flow (g/s)', rowv(-R.mo(idx)*1e3)};
end

function clear_ax(ax)
% Delete ALL children (including hidden-handle band patches) and reset axes state.
try, legend(ax,'off'); catch, end
delete(allchild(ax));
ax.XScale = 'linear';  ax.YScale = 'linear';  ax.YDir = 'normal';
ax.XLimMode = 'auto';  ax.YLimMode = 'auto';
try, ax.ZLimMode = 'auto'; catch, end
ax.YTickMode = 'auto'; ax.YTickLabelMode = 'auto';
ax.XTickMode = 'auto'; ax.XTickLabelMode = 'auto';
end

function lbl = make_gauge(parent)
lbl = uilabel(parent,'Text','-','HorizontalAlignment','center','FontSize',11, ...
    'FontWeight','bold','BackgroundColor',[0.92 0.94 1]);
end

function sc = stroke_colors()
sc = [0.10 0.40 0.90;    % intake
      0.10 0.60 0.20;    % compression
      0.85 0.20 0.10;    % power
      0.45 0.45 0.45];   % exhaust
end

function add_bands(ax, yl, withLabels)
bc = [0.88 0.93 1; 0.90 0.97 0.90; 1 0.91 0.88; 0.94 0.94 0.94];
nm = {'Intake','Compression','Power','Exhaust'};
for s = 1:4
    patch(ax,'XData',[(s-1)*180 s*180 s*180 (s-1)*180],'YData',[yl(1) yl(1) yl(2) yl(2)], ...
        'FaceColor',bc(s,:),'EdgeColor','none','HandleVisibility','off');
    if withLabels
        text(ax,(s-0.5)*180,yl(1)+0.95*(yl(2)-yl(1)),nm{s},'HorizontalAlignment','center', ...
            'FontSize',9,'Color',[0.35 0.35 0.35],'HandleVisibility','off');
    end
end
end

function c = valve_color(d)
if d > 0.3, c = [0.2 0.75 0.3]; else, c = [0.6 0.6 0.6]; end
end

function s = shortStage(st)
switch st
    case 'INTAKE (LATE)', s = 'INTAKE+';
    case 'COMPRESSION',   s = 'COMPR.';
    case 'COMBUSTION',    s = 'COMBUST.';
    case 'EXPANSION',     s = 'EXPANS.';
    case 'TRANSITION',    s = 'TRANS.';
    otherwise,            s = st;
end
end

function c = stageColor(st)
switch st
    case {'INTAKE','INTAKE (LATE)'}, c = [0.10 0.40 0.90];
    case 'COMPRESSION',              c = [0.10 0.60 0.20];
    case {'COMBUSTION','EXPANSION'}, c = [0.85 0.20 0.10];
    case 'OVERLAP',                  c = [0.55 0.20 0.70];
    otherwise,                       c = [0.35 0.35 0.35];
end
end

function s = settings_text(P)
s = sprintf('%.0f rpm, MAP %.0f kPa, spark %.0f, AFR %.1f, CR %.1f, cam x%.2f, cooling x%.1f, %.0f C', ...
    P.rpm, P.MAP/1e3, P.spark, P.AFR, P.CR, P.liftScale, P.coolCap, P.Tamb-273.15);
end

function [X,Y,Z] = tubeMesh(tt, rr, u, pv, xc, yc, n)
% Surface mesh of a tube / disc whose axis lies in the x-z plane.
%   tt - distance along the axis direction u for each mesh row
%   rr - radius for each row (0 gives a flat cap)
%   u, pv - axis direction and perpendicular direction, [x z] components
%   xc, yc - offsets in x and along the crankshaft axis (y)
phi = linspace(0, 2*pi, n+1);
tt = tt(:);  rr = rr(:);
X = xc + tt*u(1) + rr*(sin(phi)*pv(1));
Z = tt*u(2) + rr*(sin(phi)*pv(2));
Y = yc + rr*cos(phi);
end

function [X,Y,Z] = yTubeMesh(cx, cz, r, y0, y1, n)
% Tube whose axis runs along y (the crankshaft), centred at x = cx, z = cz.
phi = linspace(0, 2*pi, n+1);
X = [cx + r*cos(phi); cx + r*cos(phi)];
Z = [cz + r*sin(phi); cz + r*sin(phi)];
Y = [y0*ones(1,n+1); y1*ones(1,n+1)];
end

function h = orientedBox(ax, u, pv, t0, t1, w0, w1, y0, y1, col, alpha)
% Translucent box: t along u, w along pv, y along the crankshaft axis.
T = [t0 t1];  W = [w0 w1];  Yv = [y0 y1];
V = zeros(8,3);  k = 0;
for a1 = 1:2
    for b1 = 1:2
        for c1 = 1:2
            k = k + 1;
            V(k,:) = [T(a1)*u(1) + W(b1)*pv(1), Yv(c1), T(a1)*u(2) + W(b1)*pv(2)];
        end
    end
end
F = [1 2 4 3; 5 6 8 7; 1 2 6 5; 3 4 8 7; 1 3 7 5; 2 4 8 6];
h = patch(ax,'Vertices',V,'Faces',F,'FaceColor',col,'FaceAlpha',alpha,'EdgeColor',[0.4 0.4 0.4],'EdgeAlpha',0.5);
end

function cm = knockMap()
pos = [0 0.45 0.7 0.85 1];
col = [0.20 0.50 0.90; 0.30 0.75 0.45; 0.95 0.85 0.25; 0.92 0.45 0.15; 0.70 0.05 0.05];
cm = interp1(pos, col, linspace(0,1,64));
end

function s = mapSig(P)
s = sprintf('%.3f|%.3f|%.3f|%.3f|%.3f|%.3f', P.MAP, P.AFR, P.CR, P.liftScale, P.coolCap, P.Tamb);
end

function tf = isOn(h)
tf = strcmp(char(h.Enable), 'on');
end

function s = onoff(tf)
if tf, s = 'on'; else, s = 'off'; end
end
