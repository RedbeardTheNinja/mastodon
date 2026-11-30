// Fork-only extensions to the mastodon-custom-feeds settings UI: the
// algorithmic feed type, its step option editors and the signals links.
// This file is never overwritten by mastodon_custom_feeds:install:javascript.

import { defineMessages } from 'react-intl';

import { SignalsHeaderButtons } from '../custom_feeds_signals/header_buttons';
import { AlgorithmOptions } from '../custom_feeds_signals/step_options/algorithm_options';
import { AlgorithmicFilterOptions } from '../custom_feeds_signals/step_options/algorithmic_filter_options';

import {
  registerFeedType,
  registerHeaderButton,
  registerStepOptions,
} from './extensions';

const messages = defineMessages({
  feedTypeAlgorithmic: {
    id: 'custom_feeds.form.feed_type_algorithmic',
    defaultMessage: 'Algorithmic — score and rank posts before promoting',
  },
  preFilterPhase: {
    id: 'custom_feeds.form.pre_filter',
    defaultMessage: 'Pre-filters',
  },
  addPreFilter: {
    id: 'custom_feeds.phase.pre_filter.add',
    defaultMessage: 'Add pre-filter…',
  },
  algorithmPhase: {
    id: 'custom_feeds.form.algorithm',
    defaultMessage: 'Algorithm',
  },
  addAlgorithm: {
    id: 'custom_feeds.phase.algorithm.add',
    defaultMessage: 'Choose algorithm…',
  },
  algorithmicFilterPhase: {
    id: 'custom_feeds.form.algorithmic_filter',
    defaultMessage: 'Algorithmic filters',
  },
  addAlgorithmicFilter: {
    id: 'custom_feeds.phase.algorithmic_filter.add',
    defaultMessage: 'Add algorithmic filter…',
  },
  affinityScore: {
    id: 'custom_feeds.algorithms.affinity_score',
    defaultMessage: 'Affinity score — weighted interactions with time decay',
  },
  minScore: {
    id: 'custom_feeds.algorithmic_filters.min_score',
    defaultMessage: 'Minimum score threshold',
  },
  topKPerBatch: {
    id: 'custom_feeds.algorithmic_filters.top_k_per_batch',
    defaultMessage: 'Limit posts per run',
  },
  minSignals: {
    id: 'custom_feeds.algorithmic_filters.min_signals',
    defaultMessage: 'Require minimum signals before starting',
  },
});

registerFeedType({
  value: 'algorithmic',
  label: messages.feedTypeAlgorithmic,
  filterPhaseLabel: messages.preFilterPhase,
  filterAddLabel: messages.addPreFilter,
  phases: [
    {
      phase: 'algorithm',
      label: messages.algorithmPhase,
      addLabel: messages.addAlgorithm,
      stepTypes: [{ value: 'affinity_score', label: messages.affinityScore }],
      maxSteps: 1,
      placement: 'before_filters',
    },
    {
      phase: 'algorithmic_filter',
      label: messages.algorithmicFilterPhase,
      addLabel: messages.addAlgorithmicFilter,
      stepTypes: [
        { value: 'min_score', label: messages.minScore },
        { value: 'top_k_per_batch', label: messages.topKPerBatch },
        { value: 'min_signals', label: messages.minSignals },
      ],
      placement: 'after_filters',
    },
  ],
});

registerStepOptions('affinity_score', AlgorithmOptions, {
  batch_size: 100,
  max_pending_age_hours: 48,
});
registerStepOptions('min_score', AlgorithmicFilterOptions, { threshold: 0.1 });
registerStepOptions('top_k_per_batch', AlgorithmicFilterOptions, { k: 10 });
registerStepOptions('min_signals', AlgorithmicFilterOptions, { count: 5 });

registerHeaderButton('recommendation_signals', SignalsHeaderButtons);
