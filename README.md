# Asthma Healthcare Analytics

How well can we identify records where asthma worsened? I used SQLite to prepare 10,000 synthetic patient records and MATLAB to compare three classification models. The dataset contains 1,414 worsening events.

## What stood out

A model that predicted no worsening for anyone was 85.9% accurate on the test set. It missed all 424 worsening events. That made recall and precision especially useful for comparing models.

| Model | ROC AUC | Recall | Precision | F1 |
| --- | ---: | ---: | ---: | ---: |
| Logistic regression | 0.715 | 74.5% | 21.9% | 0.339 |
| Decision tree | 0.710 | 63.7% | 22.9% | 0.336 |
| Random forest | 0.716 | 68.6% | 23.4% | 0.349 |

Logistic regression identified 316 of the 424 events but also flagged 1,126 records incorrectly. The random forest had the highest F1 score. Their AUC estimates were close, with overlapping confidence intervals.

![ROC curves for the three models](output/figures/06_roc.png)

The analysis uses a stratified 70/30 split and five-fold cross-validation on the training set. The classification threshold was the training event rate (14.14%). These results describe synthetic data and cannot establish clinical risk or causation.

## Reading the features

The family history flag records whether a code is present. The source field includes a hypertension code, so a positive flag does not confirm a family history of asthma. The model fills 111 missing systolic readings using the median from each training fold. The test set uses the median from the full training sample.

## Run the analysis

1. Run `python prepare_data.py` from the project folder. It uses Python’s built-in SQLite support to run the [SQL scripts](sql/) on [the original records](input/asthma_records.csv) and rebuild [model_data.csv](output/data/model_data.csv).
2. In MATLAB, open the project folder and run `run('matlab/Asthma_Modelling.m')`. The script requires Statistics and Machine Learning Toolbox.
3. Review the [figures](output/figures/) and [model results](output/models/), including the [threshold comparison](output/models/cutoffs.csv) and [test results](output/models/test_results.csv).

## Projects

| Project | Links |
| --- | --- |
| Asthma Healthcare Analytics | [GitHub](https://github.com/lakshitha1629/Asthma-Healthcare-Analytics) · [Dataset](https://huggingface.co/datasets/lakshitha1629/Asthma-Healthcare-Analytics) |
| Montgomery County Crime Analysis | [GitHub](https://github.com/lakshitha1629/Montgomery-Crime-Analysis) · [Dataset](https://huggingface.co/datasets/lakshitha1629/Montgomery-Crime-Analysis) |
| Clinical Data Analysis | [GitHub](https://github.com/lakshitha1629/Clinical-Data-Analysis) · [Dataset](https://huggingface.co/datasets/lakshitha1629/Clinical-Data-Analysis) |
