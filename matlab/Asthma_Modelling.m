% Asthma worsening: exploration, modelling and evaluation
clear; clc; close all;

%% 1. Import and check the data
root = fileparts(fileparts(mfilename("fullpath")));
tables = fullfile(root, "output", "models");
figures = fullfile(root, "output", "figures");
if ~isfolder(tables), mkdir(tables); end
if ~isfolder(figures), mkdir(figures); end
T = readtable(fullfile(root, "output", "data", "model_data.csv"), "TextType", "string");
needed = ["patient_id","age","gender","smoking_status","family_history_flag", ...
    "distance_band","distance_km","systolic_mean","diabetes_flag","cvd_flag", ...
    "checks_last_12m","asthma_worsened"];
absent = setdiff(needed, string(T.Properties.VariableNames));
assert(isempty(absent), "Columns missing from the SQL export: %s", strjoin(absent, ", "))
assert(height(T) == numel(unique(T.patient_id)), "Duplicate patient IDs")
assert(all(ismember(T.asthma_worsened, [0 1])), "The outcome must be 0 or 1")

T = sortrows(T, "patient_id");
fprintf("Patients: %d, worsened: %d (%.1f%%)\n", height(T), ...
    sum(T.asthma_worsened), 100 * mean(T.asthma_worsened))
disp(table(string(T.Properties.VariableNames)', sum(ismissing(T), 1)', ...
    'VariableNames', {'Column','Missing'}))

%% 2. Convert text fields to categorical variables
% The first category is the reference level.
T.gender = categorical(T.gender, ["Female","Male","Unknown"]);
T.smoking_status = categorical(T.smoking_status, ["Not recorded","Non-smoker","Smoker"]);
T.distance_band = categorical(T.distance_band, ...
    ["10 km or more","5 to 10 km","1 to 5 km","Under 1 km","Unknown"]);
textFields = ["gender","smoking_status","distance_band"];
assert(~any(ismissing(T(:, textFields)), "all"), "Unexpected or blank category label")

%% 3. Stratified 70/30 split
rng(42);
split = cvpartition(categorical(T.asthma_worsened), "HoldOut", 0.30);
trainSet = T(training(split), :);
testSet = T(test(split), :);
yTrain = trainSet.asthma_worsened;
yTest = testSet.asthma_worsened;
fprintf("Training: %d (%d worsened), test: %d (%d worsened)\n", ...
    height(trainSet), sum(yTrain), height(testSet), sum(yTest))

%% 4. Exploratory analysis on the training data only
outcome = categorical(yTrain, [0 1], ["Not worsened","Worsened"]);
numeric = ["age","distance_km","systolic_mean"];
labels = ["Age (years)","Distance to motorway (km)","Mean systolic BP (mmHg)"];

f = newFigure([950 300]);
for i = 1:3
    subplot(1, 3, i); histogram(trainSet.(numeric(i)), 25);
    xlabel(labels(i)); ylabel("Patients"); grid on
end
saveFigure(figures, f, "01_histograms")

f = newFigure([950 320]);
for i = 1:3
    subplot(1, 3, i); boxchart(outcome, trainSet.(numeric(i)));
    ylabel(labels(i)); grid on
end
saveFigure(figures, f, "02_boxplots")

f = newFigure([620 400]);
worse = yTrain == 1;
scatter(trainSet.age(~worse), trainSet.systolic_mean(~worse), 8, [0.6 0.75 0.9], "filled");
hold on
scatter(trainSet.age(worse), trainSet.systolic_mean(worse), 8, [0.8 0.3 0.1], "filled");
xlabel(labels(1)); ylabel(labels(3)); grid on
legend("Not worsened", "Worsened", "Location", "southeast")
saveFigure(figures, f, "03_scatter")

f = newFigure([1000 340]);
groups = ["smoking_status","family_history_flag","distance_band"];
titles = ["Smoking status","Family history flag","Distance band"];
for i = 1:3
    G = groupsummary(trainSet, groups(i), "mean", "asthma_worsened");
    subplot(1, 3, i); bar(categorical(G.(groups(i))), 100 * G.mean_asthma_worsened);
    ylabel("Worsened (%)"); title(titles(i)); grid on
end
saveFigure(figures, f, "04_rates")

%% 5. Compare three models with 5-fold cross-validation
% The test set is not used here.
predictors = ["age","gender","smoking_status","family_history_flag","distance_band", ...
    "systolic_mean","diabetes_flag","cvd_flag","checks_last_12m"];
names = ["Logistic regression","Decision tree","Random forest"];
rng(42);
folds = cvpartition(categorical(yTrain), "KFold", 5);
cvAUC = zeros(5, 3);
cvScore = zeros(height(trainSet), 3);
for m = 1:3
    [cvAUC(:,m), cvScore(:,m)] = crossValidate(m, trainSet, predictors, folds);
end
CV = table(names', mean(cvAUC)', std(cvAUC)', 'VariableNames', {'Model','MeanAUC','SD'});
disp(CV)
writetable(CV, fullfile(tables, "cross_validation.csv"))

[~, best] = max(CV.MeanAUC);
fprintf("Selected model: %s (mean CV AUC %.3f)\n", names(best), CV.MeanAUC(best))

%% 6. Choose the cut-off, still on the training data
% Flag anyone whose risk is at or above the average.
cutoff = mean(yTrain);
grid01 = 0.05:0.01:0.60;
f1 = zeros(size(grid01));
for i = 1:numel(grid01)
    r = metrics("", grid01(i), yTrain, cvScore(:,best), NaN(1,3));
    f1(i) = r.F1;
end
[~, i] = max(f1);
Cutoffs = [metrics("Default 0.5", 0.5, yTrain, cvScore(:,best), NaN(1,3)); ...
    metrics("Highest F1", grid01(i), yTrain, cvScore(:,best), NaN(1,3)); ...
    metrics("Prevalence (used)", cutoff, yTrain, cvScore(:,best), NaN(1,3))];
Cutoffs = removevars(Cutoffs, ["AUC","AUC_low","AUC_high"]);
Cutoffs.Properties.VariableNames{1} = 'Rule';
disp(Cutoffs)
writetable(Cutoffs, fullfile(tables, "cutoffs.csv"))

%% 7. How much does each key factor add?
dropped = ["family_history_flag","smoking_status","distance_band"];
dropAUC = zeros(numel(dropped), 1);
for i = 1:numel(dropped)
    kept = predictors(predictors ~= dropped(i));
    dropAUC(i) = mean(crossValidate(best, trainSet, kept, folds));
end
Ablation = table(["None"; dropped'], [CV.MeanAUC(best); dropAUC], ...
    'VariableNames', {'FactorRemoved','MeanAUC'});
disp(Ablation)
writetable(Ablation, fullfile(tables, "ablation.csv"))

%% 8. Refit on all training data and evaluate on the test set
% The model and cut-off are already chosen.
[trainSet, testSet] = fillBP(trainSet, testSet);
models = cell(1, 3);
Results = metrics("Always not worsened", 0.5, yTest, zeros(size(yTest)), [0.5 NaN NaN]);
rocFig = newFigure([580 460]); hold on
for m = 1:3
    rng(42);
    models{m} = fitModel(m, trainSet, predictors, "on");
    p = riskScore(models{m}, testSet, predictors);
    [fpr, tpr, ~, auc] = perfcurve(yTest, p, 1, "NBoot", 1000, "XVals", 0:0.01:1);
    Results = [Results; metrics(names(m), cutoff, yTest, p, auc)]; %#ok<AGROW>

    figure(rocFig);
    plot(fpr(:,1), tpr(:,1), "LineWidth", 1.8, ...
        "DisplayName", sprintf("%s (AUC %.3f)", names(m), auc(1)));

    f = newFigure([460 380]);
    confusionchart(confusionmat(yTest, double(p >= cutoff), "Order", [0 1]), ...
        ["Not worsened","Worsened"], "Title", names(m));
    labels = ["logistic_regression","decision_tree","random_forest"];
    saveFigure(figures, f, "05_confusion_" + labels(m))
end
figure(rocFig);
plot([0 1], [0 1], "k--", "DisplayName", "Chance");
xlabel("False positive rate"); ylabel("True positive rate (recall)"); grid on
legend("Location", "southeast")
saveFigure(figures, rocFig, "06_roc")

disp(Results)
writetable(Results, fullfile(tables, "test_results.csv"))
chosen = Results(Results.Model == names(best), :);
fprintf("%s on the test set: finds %d of %d worsening patients, with %d false alarms\n", ...
    names(best), chosen.TP, chosen.TP + chosen.FN, chosen.FP)

%% 9. Which features matter?
% Above 1 = higher risk, below 1 = lower risk.
C = models{1}.Coefficients;
CI = exp(coefCI(models{1}));
Odds = table(string(C.Properties.RowNames), exp(C.Estimate), CI(:,1), CI(:,2), C.pValue, ...
    'VariableNames', {'Term','OddsRatio','Low95','High95','pValue'});
Odds(1, :) = [];   % intercept
disp(Odds)
writetable(Odds, fullfile(tables, "odds_ratios.csv"))

[importance, order] = sort(models{3}.OOBPermutedPredictorDeltaError);
f = newFigure([640 380]);
barh(importance); yticks(1:numel(order));
yticklabels(strrep(predictors(order), "_", " "));
xlabel("Permutation importance (random forest)"); grid on
saveFigure(figures, f, "07_importance")

%% Helper functions
function [auc, p] = crossValidate(m, data, predictors, folds)
    auc = zeros(folds.NumTestSets, 1);
    p = zeros(height(data), 1);
    for k = 1:folds.NumTestSets
        held = test(folds, k);
        [a, b] = fillBP(data(training(folds, k), :), data(held, :));
        rng(k);
        p(held) = riskScore(fitModel(m, a, predictors, "off"), b, predictors);
        [~, ~, ~, auc(k)] = perfcurve(b.asthma_worsened, p(held), 1);
    end
end

function [a, b] = fillBP(a, b)
    % Use the median of the fitting data only.
    m = median(a.systolic_mean, "omitnan");
    a.systolic_mean = fillmissing(a.systolic_mean, "constant", m);
    b.systolic_mean = fillmissing(b.systolic_mean, "constant", m);
end

function model = fitModel(m, data, predictors, importance)
    X = data(:, predictors);
    y = data.asthma_worsened;
    switch m
        case 1
            X.asthma_worsened = y;
            model = fitglm(X, "linear", "ResponseVar", "asthma_worsened", ...
                "Distribution", "binomial");
        case 2
            % Without these options the tree becomes one leaf.
            model = fitctree(X, y, "MinLeafSize", 100, "MergeLeaves", "off", "Prune", "off");
        case 3
            model = TreeBagger(200, X, y, "Method", "classification", ...
                "MinLeafSize", 20, "OOBPredictorImportance", importance);
    end
end

function p = riskScore(model, data, predictors)
    X = data(:, predictors);
    if isa(model, "GeneralizedLinearModel")
        p = predict(model, X);
    else
        [~, s] = predict(model, X);
        p = s(:, string(model.ClassNames) == "1");
    end
    assert(all(isfinite(p)), "Missing prediction: check for blanks in the predictors")
end

function r = metrics(name, cutoff, y, p, auc)
    C = confusionmat(y, double(p >= cutoff), "Order", [0 1]);
    TN = C(1,1); FP = C(1,2); FN = C(2,1); TP = C(2,2);
    r = table(string(name), cutoff, (TP+TN)/numel(y), TP/(TP+FP), TP/(TP+FN), ...
        TN/(TN+FP), 2*TP/(2*TP+FP+FN), auc(1), auc(2), auc(3), TN, FP, FN, TP, ...
        'VariableNames', {'Model','Cutoff','Accuracy','Precision','Recall', ...
        'Specificity','F1','AUC','AUC_low','AUC_high','TN','FP','FN','TP'});
end

function f = newFigure(sz)
    f = figure("Position", [100 100 sz], "Color", "white");
    if exist("theme") > 0, theme(f, "light"); end %#ok<EXIST>
end

function saveFigure(figures, f, name)
    exportgraphics(f, fullfile(figures, name + ".png"), "Resolution", 300)
end
