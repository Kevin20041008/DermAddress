function summaryTable = sdt_09_run_multiscale_recovery()
%SDT_09_RUN_MULTISCALE_RECOVERY
% Run Blind / Prior / Temporal recovery on the six CLEAN multiscale cases:
%
%   0.75x, 0.90x, 1.10x, 1.25x, 1.50x, 2.00x
%
% IMPORTANT
% ---------
% - The recovery methods NEVER use the requested multiplier or GT mask.
% - Shrink and growth are both handled.
% - No Statistics and Machine Learning Toolbox is required.
% - This script only performs recovery. Quantitative evaluation is done
%   later in sdt_10_evaluate_multiscale_clean.
%
% Method definitions
% ------------------
% Blind:
%   Uses only the current follow-up observation. A lesion-likeness score
%   based on redness is thresholded automatically with Otsu's method.
%   The connected component containing the strongest lesion-like face is
%   retained.
%
% Prior:
%   Uses the baseline target only as a spatial prior, but does NOT force all
%   baseline faces to remain lesion. A current lesion-likeness threshold is
%   estimated from the baseline observation and then applied to the current
%   follow-up observation. Candidate components touching the baseline prior
%   or its immediate neighbourhood are retained. Therefore both shrink and
%   growth are possible.
%
% Temporal:
%   Starts from the baseline lesion state and uses the baseline-to-follow-up
%   colour-change field to decide which faces changed state:
%
%       add    = changed & previously background & currently lesion-like
%       remove = changed & previously lesion     & currently background-like
%
%   Final temporal mask = (baseline | add) & ~remove
%
% Outputs
% -------
% <scanWorkFolder>/stage1/multiscale_recovery_clean/
%   multiscale_recovery_summary.csv
%   multiscale_recovery_summary_report.txt
%   multiscale_recovery_preview.png
%   case_075/recovery_075.mat
%   ...
%
% The summary contains only prediction counts / areas / runtimes and method
% thresholds. Accuracy metrics are deliberately deferred to sdt_10.

clc;
close all;

cfg = sdt_config();

fprintf('\n============================================================\n');
fprintf('STAGE 1F: MULTISCALE CLEAN RECOVERY\n');
fprintf('Blind / Prior / Temporal | shrink + growth supported\n');
fprintf('Toolbox-free implementation\n');
fprintf('============================================================\n');

%% ============================================================
% 1. CASES / PATHS
% =============================================================

caseCodes = {'075','090','110','125','150','200'};
nCases = numel(caseCodes);

stage1Folder = fullfile(cfg.scanWorkFolder, 'stage1');
inputRoot = fullfile(stage1Folder, 'multiscale_clean');
outputRoot = fullfile(stage1Folder, 'multiscale_recovery_clean');

assert(isfolder(inputRoot), ...
    'Missing multiscale clean folder: %s', inputRoot);

if ~isfolder(outputRoot)
    mkdir(outputRoot);
end

summaryCsvFile = fullfile(outputRoot, ...
    'multiscale_recovery_summary.csv');

summaryReportFile = fullfile(outputRoot, ...
    'multiscale_recovery_summary_report.txt');

summaryPreviewFile = fullfile(outputRoot, ...
    'multiscale_recovery_preview.png');

%% ============================================================
% 2. PREALLOCATE SUMMARY
% =============================================================

CaseCode = strings(nCases,1);
Direction = strings(nCases,1);
RequestedMultiplier = zeros(nCases,1);

GTFaces = zeros(nCases,1);

BlindFaces = zeros(nCases,1);
PriorFaces = zeros(nCases,1);
TemporalFaces = zeros(nCases,1);

BlindArea_cm2 = zeros(nCases,1);
PriorArea_cm2 = zeros(nCases,1);
TemporalArea_cm2 = zeros(nCases,1);

BlindThreshold = zeros(nCases,1);
PriorThreshold = zeros(nCases,1);
TemporalChangeThreshold = zeros(nCases,1);

BlindRuntime_s = zeros(nCases,1);
PriorRuntime_s = zeros(nCases,1);
TemporalRuntime_s = zeros(nCases,1);

% Keep masks / observations for one overview figure.
previewU = cell(nCases,1);
previewV = cell(nCases,1);
previewRGB = cell(nCases,1);
previewGT = cell(nCases,1);
previewBlind = cell(nCases,1);
previewPrior = cell(nCases,1);
previewTemporal = cell(nCases,1);

%% ============================================================
% 3. LOOP OVER SIX CASES
% =============================================================

for caseIndex = 1:nCases

    code = caseCodes{caseIndex};

    inputCaseFolder = fullfile(inputRoot, ['case_' code]);
    inputMatFile = fullfile(inputCaseFolder, ['case_' code '.mat']);

    assert(isfile(inputMatFile), ...
        'Missing multiscale case MAT: %s', inputMatFile);

    fprintf('\n------------------------------------------------------------\n');
    fprintf('CASE %s\n', code);
    fprintf('------------------------------------------------------------\n');

    S = load(inputMatFile, 'caseData');
    caseData = S.caseData;

    requiredFields = { ...
        'caseCode', ...
        'direction', ...
        'areaMultiplierRequested', ...
        'localFaceIDs', ...
        'localAreaCm2', ...
        'localUcm', ...
        'localVcm', ...
        'baselineMask', ...
        'followupGTMask', ...
        'baselineSyntheticRGB', ...
        'followupSyntheticRGB'};

    for k = 1:numel(requiredFields)
        assert(isfield(caseData, requiredFields{k}), ...
            'Case %s missing field: %s', code, requiredFields{k});
    end

    localFaceIDs = double(caseData.localFaceIDs(:));
    localArea = double(caseData.localAreaCm2(:));
    localU = double(caseData.localUcm(:));
    localV = double(caseData.localVcm(:));

    baselineMask = logical(caseData.baselineMask(:));
    followupGTMask = logical(caseData.followupGTMask(:));

    baselineRGB = double(caseData.baselineSyntheticRGB);
    followupRGB = double(caseData.followupSyntheticRGB);

    nLocal = numel(localFaceIDs);

    assert(numel(localArea) == nLocal, ...
        'Case %s localArea size mismatch.', code);

    assert(numel(localU) == nLocal && numel(localV) == nLocal, ...
        'Case %s local UV size mismatch.', code);

    assert(numel(baselineMask) == nLocal && ...
        numel(followupGTMask) == nLocal, ...
        'Case %s mask size mismatch.', code);

    assert(size(baselineRGB,1) == nLocal && size(baselineRGB,2) == 3, ...
        'Case %s baseline RGB size mismatch.', code);

    assert(size(followupRGB,1) == nLocal && size(followupRGB,2) == 3, ...
        'Case %s follow-up RGB size mismatch.', code);

    fprintf('Direction            : %s\n', caseData.direction);
    fprintf('Requested multiplier : %.2f x\n', ...
        double(caseData.areaMultiplierRequested));
    fprintf('GT faces             : %d\n', nnz(followupGTMask));

    %% --------------------------------------------------------
    % Build local graph
    % ---------------------------------------------------------

    DT = delaunayTriangulation(localU, localV);
    E = edges(DT);
    G = graph(E(:,1), E(:,2));

    %% --------------------------------------------------------
    % Common scores
    % ---------------------------------------------------------

    baselineRedness = redness_score(baselineRGB);
    followupRedness = redness_score(followupRGB);

    changeField = sqrt(sum((followupRGB - baselineRGB).^2, 2));

    %% ========================================================
    % METHOD 1: BLIND
    % =========================================================

    t = tic;

    blindThreshold = otsu_threshold(followupRedness);
    blindCandidate = followupRedness >= blindThreshold;

    [~, blindSeed] = max(followupRedness);

    blindMask = keep_component_with_seed( ...
        G, ...
        blindCandidate, ...
        blindSeed);

    % Defensive fallback only if thresholding leaves a tiny region.
    if nnz(blindMask) < 20

        [~, idxSort] = sort(followupRedness, 'descend');

        highMask = false(nLocal,1);
        nHigh = max(20, round(0.01 * nLocal));
        highMask(idxSort(1:nHigh)) = true;

        blindMask = keep_component_with_seed( ...
            G, ...
            highMask, ...
            blindSeed);
    end

    blindRuntime = toc(t);

    %% ========================================================
    % METHOD 2: PRIOR
    % =========================================================

    t = tic;

    % Estimate lesion/background separation from BASELINE observation.
    lesionRef = median(baselineRedness(baselineMask));
    backgroundRef = median(baselineRedness(~baselineMask));

    priorThreshold = 0.5 * (lesionRef + backgroundRef);

    % Crucially, do NOT force the entire baseline mask into the prediction.
    % This allows contraction.
    priorCandidate = followupRedness >= priorThreshold;

    priorSeedRegion = neighbor_mask(G, baselineMask);

    priorMask = keep_components_touching_seedmask( ...
        G, ...
        priorCandidate, ...
        priorSeedRegion);

    priorRuntime = toc(t);

    %% ========================================================
    % METHOD 3: TEMPORAL, BIDIRECTIONAL
    % =========================================================

    t = tic;

    % Toolbox-free robust threshold for the baseline-to-follow-up change.
    changeMedian = median(changeField);
    changeMAD = median(abs(changeField - changeMedian));

    temporalChangeThreshold = max(0.5, ...
        changeMedian + 3 * changeMAD);

    changedCandidate = changeField > temporalChangeThreshold;

    % Current lesion-like classification uses the same baseline-derived
    % threshold as Prior. This is not GT-dependent.
    currentLesionLike = followupRedness >= priorThreshold;

    % State transitions:
    % background -> lesion
    addCandidate = ...
        changedCandidate & ...
        ~baselineMask & ...
        currentLesionLike;

    % lesion -> background
    removeCandidate = ...
        changedCandidate & ...
        baselineMask & ...
        ~currentLesionLike;

    % Restrict additions to components that touch the previous lesion
    % neighbourhood. This avoids remote colour-change islands.
    baselineNeighbour = neighbor_mask(G, baselineMask);

    addMask = keep_components_touching_seedmask( ...
        G, ...
        addCandidate, ...
        baselineNeighbour);

    % Removals are already constrained to the baseline lesion. To avoid
    % isolated single-face colour fluctuations, keep removal components that
    % touch the baseline boundary or lie inside a connected changed region.
    baselineBoundary = boundary_mask_from_graph(baselineMask, G);
    removalSeedRegion = neighbor_mask(G, baselineBoundary);

    removeMask = keep_components_touching_seedmask( ...
        G, ...
        removeCandidate, ...
        removalSeedRegion);

    temporalMask = (baselineMask | addMask) & ~removeMask;

    temporalRuntime = toc(t);

    %% --------------------------------------------------------
    % Save per-case recovery
    % ---------------------------------------------------------

    outputCaseFolder = fullfile(outputRoot, ['case_' code]);

    if ~isfolder(outputCaseFolder)
        mkdir(outputCaseFolder);
    end

    recoveryMatFile = fullfile( ...
        outputCaseFolder, ...
        ['recovery_' code '.mat']);

    recoveryReportFile = fullfile( ...
        outputCaseFolder, ...
        ['recovery_' code '_report.txt']);

    recovery = struct();

    recovery.caseCode = code;
    recovery.caseName = caseData.caseName;
    recovery.scanBase = caseData.scanBase;

    recovery.direction = caseData.direction;
    recovery.areaMultiplierRequested = ...
        double(caseData.areaMultiplierRequested);

    recovery.sourceCaseMat = inputMatFile;

    recovery.localFaceIDs = localFaceIDs;
    recovery.localAreaCm2 = localArea;
    recovery.localUcm = localU;
    recovery.localVcm = localV;

    % GT is carried only for later evaluation / plotting.
    % None of the recovery rules above reads it.
    recovery.followupGTMask = followupGTMask;
    recovery.baselineMask = baselineMask;

    recovery.baselineSyntheticRGB = uint8(round(baselineRGB));
    recovery.followupSyntheticRGB = uint8(round(followupRGB));

    recovery.followupRednessScore = followupRedness;
    recovery.changeFieldScore = changeField;

    recovery.blindMask = blindMask;
    recovery.priorMask = priorMask;
    recovery.temporalMask = temporalMask;

    recovery.temporalAddMask = addMask;
    recovery.temporalRemoveMask = removeMask;

    recovery.blindThreshold = blindThreshold;
    recovery.priorThreshold = priorThreshold;
    recovery.temporalChangeThreshold = temporalChangeThreshold;

    recovery.runtimeSeconds = struct( ...
        'blind', blindRuntime, ...
        'prior', priorRuntime, ...
        'temporal', temporalRuntime);

    recovery.createdTime = char(datetime( ...
        'now', ...
        'Format', 'yyyy-MM-dd HH:mm:ss'));

    save(recoveryMatFile, 'recovery', '-v7.3');

    %% --------------------------------------------------------
    % Per-case report
    % ---------------------------------------------------------

    fid = fopen(recoveryReportFile, 'wt');

    if fid == -1
        error('Could not write recovery report: %s', recoveryReportFile);
    end

    fprintf(fid, 'MULTISCALE CLEAN RECOVERY REPORT\n');
    fprintf(fid, 'Generated: %s\n', recovery.createdTime);
    fprintf(fid, 'Case code: %s\n', code);
    fprintf(fid, 'Case: %s\n', recovery.caseName);
    fprintf(fid, 'Scan: %s\n', recovery.scanBase);
    fprintf(fid, 'Direction: %s\n', recovery.direction);
    fprintf(fid, 'Requested multiplier: %.12f\n\n', ...
        recovery.areaMultiplierRequested);

    fprintf(fid, 'Prediction face counts:\n');
    fprintf(fid, '  Blind: %d\n', nnz(blindMask));
    fprintf(fid, '  Prior: %d\n', nnz(priorMask));
    fprintf(fid, '  Temporal: %d\n\n', nnz(temporalMask));

    fprintf(fid, 'Prediction areas cm^2:\n');
    fprintf(fid, '  Blind: %.12f\n', sum(localArea(blindMask)));
    fprintf(fid, '  Prior: %.12f\n', sum(localArea(priorMask)));
    fprintf(fid, '  Temporal: %.12f\n\n', sum(localArea(temporalMask)));

    fprintf(fid, 'Thresholds:\n');
    fprintf(fid, '  Blind redness threshold: %.12f\n', blindThreshold);
    fprintf(fid, '  Prior redness threshold: %.12f\n', priorThreshold);
    fprintf(fid, '  Temporal change threshold: %.12f\n\n', ...
        temporalChangeThreshold);

    fprintf(fid, 'Temporal transitions:\n');
    fprintf(fid, '  Added faces: %d\n', nnz(addMask));
    fprintf(fid, '  Removed faces: %d\n\n', nnz(removeMask));

    fprintf(fid, 'Runtime seconds:\n');
    fprintf(fid, '  Blind: %.9f\n', blindRuntime);
    fprintf(fid, '  Prior: %.9f\n', priorRuntime);
    fprintf(fid, '  Temporal: %.9f\n\n', temporalRuntime);

    fprintf(fid, 'Recovery MAT: %s\n', recoveryMatFile);

    fclose(fid);

    %% --------------------------------------------------------
    % Fill summary
    % ---------------------------------------------------------

    CaseCode(caseIndex) = string(code);
    Direction(caseIndex) = string(caseData.direction);
    RequestedMultiplier(caseIndex) = ...
        double(caseData.areaMultiplierRequested);

    GTFaces(caseIndex) = nnz(followupGTMask);

    BlindFaces(caseIndex) = nnz(blindMask);
    PriorFaces(caseIndex) = nnz(priorMask);
    TemporalFaces(caseIndex) = nnz(temporalMask);

    BlindArea_cm2(caseIndex) = sum(localArea(blindMask));
    PriorArea_cm2(caseIndex) = sum(localArea(priorMask));
    TemporalArea_cm2(caseIndex) = sum(localArea(temporalMask));

    BlindThreshold(caseIndex) = blindThreshold;
    PriorThreshold(caseIndex) = priorThreshold;
    TemporalChangeThreshold(caseIndex) = temporalChangeThreshold;

    BlindRuntime_s(caseIndex) = blindRuntime;
    PriorRuntime_s(caseIndex) = priorRuntime;
    TemporalRuntime_s(caseIndex) = temporalRuntime;

    previewU{caseIndex} = localU;
    previewV{caseIndex} = localV;
    previewRGB{caseIndex} = followupRGB;
    previewGT{caseIndex} = followupGTMask;
    previewBlind{caseIndex} = blindMask;
    previewPrior{caseIndex} = priorMask;
    previewTemporal{caseIndex} = temporalMask;

    fprintf('Predicted faces: Blind %d | Prior %d | Temporal %d\n', ...
        nnz(blindMask), nnz(priorMask), nnz(temporalMask));

    fprintf('Temporal transitions: +%d / -%d faces\n', ...
        nnz(addMask), nnz(removeMask));

    fprintf('Runtime (s): Blind %.4f | Prior %.4f | Temporal %.4f\n', ...
        blindRuntime, priorRuntime, temporalRuntime);
end

%% ============================================================
% 4. SAVE SUMMARY TABLE
% =============================================================

summaryTable = table( ...
    CaseCode, ...
    Direction, ...
    RequestedMultiplier, ...
    GTFaces, ...
    BlindFaces, ...
    PriorFaces, ...
    TemporalFaces, ...
    BlindArea_cm2, ...
    PriorArea_cm2, ...
    TemporalArea_cm2, ...
    BlindThreshold, ...
    PriorThreshold, ...
    TemporalChangeThreshold, ...
    BlindRuntime_s, ...
    PriorRuntime_s, ...
    TemporalRuntime_s);

writetable(summaryTable, summaryCsvFile);

%% ============================================================
% 5. OVERVIEW PREVIEW
% =============================================================

% One row per case, columns = GT / Blind / Prior / Temporal.
fig = figure( ...
    'Color', 'w', ...
    'Name', 'Multiscale clean recovery', ...
    'NumberTitle', 'off', ...
    'Position', [50 50 1900 1500]);

tiledlayout(fig, nCases, 4, ...
    'TileSpacing', 'compact', ...
    'Padding', 'compact');

outlineColors = { ...
    [0.85 0.10 0.10], ...
    [0.90 0.55 0.10], ...
    [0.10 0.55 0.90], ...
    [0.15 0.70 0.20]};

for caseIndex = 1:nCases

    U = previewU{caseIndex};
    V = previewV{caseIndex};
    RGB = previewRGB{caseIndex} ./ 255;

    masks = { ...
        previewGT{caseIndex}, ...
        previewBlind{caseIndex}, ...
        previewPrior{caseIndex}, ...
        previewTemporal{caseIndex}};

    names = {'GT','Blind','Prior','Temporal'};

    for columnIndex = 1:4

        ax = nexttile;

        scatter(ax, U, V, 5, RGB, 'filled');
        hold(ax, 'on');

        m = masks{columnIndex};

        scatter(ax, ...
            U(m), ...
            V(m), ...
            6, ...
            'o', ...
            'MarkerEdgeColor', outlineColors{columnIndex}, ...
            'LineWidth', 0.4);

        axis(ax, 'equal');
        grid(ax, 'off');

        if columnIndex == 1
            ylabel(ax, sprintf('%s\n%s', ...
                caseCodes{caseIndex}, ...
                char(Direction(caseIndex))));
        else
            ylabel(ax, '');
        end

        if caseIndex == 1
            title(ax, names{columnIndex});
        end

        xticks(ax, []);
        yticks(ax, []);
    end
end

sgtitle(fig, ...
    'Six clean area-change cases: GT / Blind / Prior / Temporal');

exportgraphics(fig, summaryPreviewFile, 'Resolution', 180);
close(fig);

%% ============================================================
% 6. SUMMARY REPORT
% =============================================================

fid = fopen(summaryReportFile, 'wt');

if fid == -1
    error('Could not write summary report: %s', summaryReportFile);
end

fprintf(fid, 'MULTISCALE CLEAN RECOVERY SUMMARY\n');
fprintf(fid, 'Generated: %s\n\n', ...
    char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss')));

fprintf(fid, ['Recovery methods do not use requested multiplier or GT ' ...
    'during prediction.\n']);
fprintf(fid, ['Temporal method supports both background->lesion additions ' ...
    'and lesion->background removals.\n\n']);

for k = 1:nCases

    fprintf(fid, '[%s] %s | requested %.2fx\n', ...
        char(CaseCode(k)), ...
        char(Direction(k)), ...
        RequestedMultiplier(k));

    fprintf(fid, '  GT faces: %d\n', GTFaces(k));
    fprintf(fid, '  Blind faces: %d | area %.12f\n', ...
        BlindFaces(k), BlindArea_cm2(k));
    fprintf(fid, '  Prior faces: %d | area %.12f\n', ...
        PriorFaces(k), PriorArea_cm2(k));
    fprintf(fid, '  Temporal faces: %d | area %.12f\n', ...
        TemporalFaces(k), TemporalArea_cm2(k));

    fprintf(fid, '  thresholds: Blind %.6f | Prior %.6f | Temporal-change %.6f\n', ...
        BlindThreshold(k), ...
        PriorThreshold(k), ...
        TemporalChangeThreshold(k));

    fprintf(fid, '  runtimes: Blind %.6f | Prior %.6f | Temporal %.6f\n\n', ...
        BlindRuntime_s(k), ...
        PriorRuntime_s(k), ...
        TemporalRuntime_s(k));
end

fprintf(fid, 'Summary CSV: %s\n', summaryCsvFile);
fprintf(fid, 'Preview: %s\n', summaryPreviewFile);

fclose(fid);

%% ============================================================
% 7. FINAL CONSOLE OUTPUT
% =============================================================

fprintf('\n============================================================\n');
fprintf('MULTISCALE RECOVERY COMPLETE\n');
fprintf('============================================================\n');

disp(summaryTable);

fprintf('Summary CSV   : %s\n', summaryCsvFile);
fprintf('Summary report: %s\n', summaryReportFile);
fprintf('Preview       : %s\n', summaryPreviewFile);

fprintf('\nSTOP HERE after this step.\n');
fprintf('Do NOT interpret method superiority yet.\n');
fprintf('Next step will compute Dice/Jaccard/area error for all six cases.\n');

end

%% ============================================================
% LOCAL FUNCTIONS
% =============================================================

function score = redness_score(rgb)

rgb = double(rgb);

score = ...
    rgb(:,1) - ...
    0.5 * (rgb(:,2) + rgb(:,3));

end

function threshold = otsu_threshold(x)

x = double(x(:));

xmin = min(x);
xmax = max(x);

if xmax <= xmin + eps
    threshold = xmin;
    return;
end

nBins = 256;
binEdges = linspace(xmin, xmax, nBins + 1);

counts = histcounts(x, binEdges);
counts = counts(:);

probability = counts / max(sum(counts), 1);

omega = cumsum(probability);

centres = 0.5 * ...
    (binEdges(1:end-1) + binEdges(2:end));

mu = cumsum(probability .* centres(:));
muTotal = mu(end);

denominator = omega .* (1 - omega);
denominator(denominator < eps) = eps;

betweenClassVariance = ...
    (muTotal * omega - mu).^2 ./ denominator;

[~, index] = max(betweenClassVariance);

threshold = centres(index);

end

function outputMask = keep_component_with_seed( ...
    G, ...
    candidateMask, ...
    seedIndex)

candidateMask = logical(candidateMask(:));
outputMask = false(size(candidateMask));

if seedIndex < 1 || ...
        seedIndex > numel(candidateMask) || ...
        ~candidateMask(seedIndex)

    return;
end

candidateIndices = find(candidateMask);

if isempty(candidateIndices)
    return;
end

subG = subgraph(G, candidateIndices);
componentLabel = conncomp(subG);

subSeed = find(candidateIndices == seedIndex, 1, 'first');

if isempty(subSeed)
    return;
end

targetComponent = componentLabel(subSeed);

keepSub = ...
    componentLabel == targetComponent;

outputMask(candidateIndices(keepSub)) = true;

end

function outputMask = keep_components_touching_seedmask( ...
    G, ...
    candidateMask, ...
    seedMask)

candidateMask = logical(candidateMask(:));
seedMask = logical(seedMask(:));

outputMask = false(size(candidateMask));

candidateIndices = find(candidateMask);

if isempty(candidateIndices)
    return;
end

subG = subgraph(G, candidateIndices);
componentLabel = conncomp(subG);

if isempty(componentLabel)
    return;
end

touchComponent = false(max(componentLabel),1);

seedCandidate = candidateMask & seedMask;

if any(seedCandidate)

    seedCandidateIndices = find(seedCandidate);

    [isPresent, location] = ...
        ismember(seedCandidateIndices, candidateIndices);

    location = location(isPresent);

    if ~isempty(location)
        touchComponent(componentLabel(location)) = true;
    end
end

keepSub = touchComponent(componentLabel);

outputMask(candidateIndices(keepSub)) = true;

end

function neighbourMask = neighbor_mask(G, seedMask)

seedMask = logical(seedMask(:));
neighbourMask = seedMask;

seedIndices = find(seedMask);

for k = 1:numel(seedIndices)

    n = neighbors(G, seedIndices(k));

    neighbourMask(n) = true;
end

end

function boundaryMask = boundary_mask_from_graph(mask, G)

mask = logical(mask(:));
boundaryMask = false(size(mask));

insideIndices = find(mask);

for k = 1:numel(insideIndices)

    idx = insideIndices(k);
    n = neighbors(G, idx);

    if isempty(n)
        boundaryMask(idx) = true;
    elseif any(~mask(n))
        boundaryMask(idx) = true;
    end
end

end
