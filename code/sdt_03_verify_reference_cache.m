function summary = sdt_03_verify_reference_cache()
%SDT_03_VERIFY_REFERENCE_CACHE Check cache integrity and make a light preview.
%
% This is the checkpoint before any lesion / perturbation experiment.
% Send the generated TXT report back before proceeding to Stage 1.

cfg = sdt_config();
ensureFolder(cfg.reportFolder);
ensureFolder(cfg.figureFolder);

required = {cfg.geometryCacheFile, cfg.textureCacheFile, cfg.featureCacheFile};
for k = 1:numel(required)
    assert(isfile(required{k}), 'Missing cache: %s\nRun sdt_02_build_reference_cache first.', required{k});
end

source = load(cfg.geometryCacheFile,'sourceMeta');
metaLoad = load(cfg.featureCacheFile,'featureMeta');
featureMeta = metaLoad.featureMeta;

fInfo = whos('-file',cfg.geometryCacheFile,'F');
nFaces = fInfo.size(1);
featureMat = matfile(cfg.featureCacheFile);

% MAT-file partial indexing does not support an arbitrary vector of row
% indices. Therefore use a constant-stride range so that the requested rows
% are equally spaced and can be streamed without loading all 9 million faces.
sampleNTarget = min(cfg.previewMaxFaces,nFaces);
sampleStride = max(1,ceil(double(nFaces) / double(sampleNTarget)));
sampleIDs = 1:sampleStride:nFaces;

centers = featureMat.CenterXYZ(1:sampleStride:nFaces,:);
areas = featureMat.Area(1:sampleStride:nFaces,1);
rgb = featureMat.RGB(1:sampleStride:nFaces,:);

finiteMask = all(isfinite(centers),2) & isfinite(areas);
positiveAreaMask = areas > 0;
validRgbMask = all(rgb >= 0 & rgb <= 255,2); %#ok<NASGU>

summary = struct();
summary.caseName = cfg.caseName;
summary.scanBase = cfg.scanBase;
summary.nFaces = nFaces;
summary.sampleCount = numel(sampleIDs);
summary.finiteFraction = mean(finiteMask);
summary.positiveAreaFraction = mean(positiveAreaMask);
summary.sampleAreaMedian_cm2 = median(double(areas(positiveAreaMask)));
summary.sampleAreaP95_cm2 = percentile(double(areas(positiveAreaMask)),95);
summary.totalSurfaceArea_cm2 = featureMeta.totalSurfaceArea;
summary.centerMin_cm = featureMeta.centerMin;
summary.centerMax_cm = featureMeta.centerMax;
summary.extent_cm = featureMeta.centerMax - featureMeta.centerMin;
summary.sourceUnit = source.sourceMeta.sourceUnit;
summary.scaleToCm = source.sourceMeta.scaleToCm;

fprintf('\n============================================================\n');
fprintf('REFERENCE CACHE VERIFICATION\n');
fprintf('Case: %s | Scan: %s\n',cfg.caseName,cfg.scanBase);
fprintf('Faces: %d\n',nFaces);
fprintf('Extent cm: %.3f x %.3f x %.3f\n',summary.extent_cm);
fprintf('Total surface area: %.3f cm^2\n',summary.totalSurfaceArea_cm2);
fprintf('Finite sample fraction: %.6f\n',summary.finiteFraction);
fprintf('Positive-area fraction: %.6f\n',summary.positiveAreaFraction);
fprintf('============================================================\n');

% Deterministic preview.
rng(cfg.randomSeed);
h = figure('Color','w','Visible','off','Units','pixels','Position',[100 100 1400 900]);
ax = axes('Parent',h);
scatter3(ax,double(centers(:,1)),double(centers(:,2)),double(centers(:,3)), ...
    3,double(rgb)/255,'.');
axis(ax,'equal'); axis(ax,'vis3d'); grid(ax,'off'); box(ax,'off');
xlabel(ax,'X (cm)'); ylabel(ax,'Y (cm)'); zlabel(ax,'Z (cm)');
title(ax,sprintf('%s / %s - sampled surface elements',cfg.caseName,cfg.scanBase), ...
    'Interpreter','none');
view(ax,3);
exportgraphics(h,cfg.previewFigureFile,'Resolution',220,'BackgroundColor','white');
close(h);

fid = fopen(cfg.verifyReportFile,'wt');
cleanup = onCleanup(@() closeIfValid(fid));
if fid ~= -1
    fprintf(fid,'REFERENCE CACHE VERIFY REPORT\n');
    fprintf(fid,'Generated: %s\n',char(datetime('now')));
    fprintf(fid,'Case: %s\n',cfg.caseName);
    fprintf(fid,'Scan: %s\n',cfg.scanBase);
    fprintf(fid,'Source unit: %s\n',summary.sourceUnit);
    fprintf(fid,'Scale to cm: %.12g\n',summary.scaleToCm);
    fprintf(fid,'Faces: %d\n',summary.nFaces);
    fprintf(fid,'Sampled faces: %d\n',summary.sampleCount);
    fprintf(fid,'Center min cm: %.9f %.9f %.9f\n',summary.centerMin_cm);
    fprintf(fid,'Center max cm: %.9f %.9f %.9f\n',summary.centerMax_cm);
    fprintf(fid,'Extent cm: %.9f %.9f %.9f\n',summary.extent_cm);
    fprintf(fid,'Total surface area cm^2: %.12f\n',summary.totalSurfaceArea_cm2);
    fprintf(fid,'Finite sample fraction: %.12f\n',summary.finiteFraction);
    fprintf(fid,'Positive area fraction: %.12f\n',summary.positiveAreaFraction);
    fprintf(fid,'Sample triangle area median cm^2: %.12g\n',summary.sampleAreaMedian_cm2);
    fprintf(fid,'Sample triangle area p95 cm^2: %.12g\n',summary.sampleAreaP95_cm2);
    fprintf(fid,'Preview: %s\n',cfg.previewFigureFile);
end

if summary.finiteFraction < 0.999999
    warning('Some sampled centers/areas are non-finite. Do not proceed yet.');
end
if summary.positiveAreaFraction < 0.999
    warning('Some sampled triangles have zero/non-positive area. Inspect before proceeding.');
end

fprintf('Preview saved: %s\n',cfg.previewFigureFile);
fprintf('Report saved : %s\n',cfg.verifyReportFile);
fprintf('\nSTOP HERE for now. Send me the verify report and preview image.\n');
fprintf('After that we will build Stage 1 lesion + multi-multiplier + perturbation experiments.\n');

end

function ensureFolder(pathValue)
    if ~isfolder(pathValue), mkdir(pathValue); end
end

function p = percentile(x,q)
    x = sort(x(:));
    if isempty(x), p = NaN; return; end
    pos = 1 + (numel(x)-1) * q/100;
    lo = floor(pos); hi = ceil(pos);
    if lo == hi
        p = x(lo);
    else
        p = x(lo) + (pos-lo) * (x(hi)-x(lo));
    end
end

function closeIfValid(fid)
    if fid ~= -1, fclose(fid); end
end
