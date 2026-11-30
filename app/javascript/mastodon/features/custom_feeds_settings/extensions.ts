// Extension points for the custom feeds settings UI.
//
// Host apps register additional feed types, step option editors and column
// header buttons from `extensions.local.ts` (created once by
// `bin/rails mastodon_custom_feeds:install:javascript` and never overwritten),
// so they never have to edit the gem's own components.

import { createElement } from 'react';
import type { ComponentType, ReactNode } from 'react';

import type { MessageDescriptor } from 'react-intl';

export interface StepOptionsProps {
  stepType: string;
  options: Record<string, unknown>;
  onChange: (options: Record<string, unknown>) => void;
}

export interface StepTypeChoice {
  value: string;
  label: MessageDescriptor;
}

/** An extra pipeline phase contributed by a feed type. */
export interface ExtraPhase {
  /** Must match a phase the backend feed type declares in `extra_phases`. */
  phase: string;
  label: MessageDescriptor;
  addLabel: MessageDescriptor;
  stepTypes: StepTypeChoice[];
  maxSteps?: number;
  /** Where the section is rendered relative to the built-in filter phase. */
  placement: 'before_filters' | 'after_filters';
}

export interface FeedTypeExtension {
  /** Must match a backend `CustomFeeds::FeedTypes::Base.key`. */
  value: string;
  label: MessageDescriptor;
  phases?: ExtraPhase[];
  /** Optional relabelling of the built-in filter phase for this feed type. */
  filterPhaseLabel?: MessageDescriptor;
  filterAddLabel?: MessageDescriptor;
}

interface StepOptionsExtension {
  component: ComponentType<StepOptionsProps>;
  defaults?: Record<string, unknown>;
}

const feedTypes = new Map<string, FeedTypeExtension>();
const stepOptions = new Map<string, StepOptionsExtension>();
const headerButtons = new Map<string, ComponentType>();

export const registerFeedType = (extension: FeedTypeExtension) => {
  feedTypes.set(extension.value, extension);
};

export const registerStepOptions = (
  stepType: string,
  component: ComponentType<StepOptionsProps>,
  defaults?: Record<string, unknown>,
) => {
  stepOptions.set(stepType, { component, defaults });
};

/** Render an extra button in the Custom Feeds column header. */
export const registerHeaderButton = (key: string, component: ComponentType) => {
  headerButtons.set(key, component);
};

export const getFeedTypes = (): FeedTypeExtension[] => [...feedTypes.values()];

export const getFeedType = (value: string): FeedTypeExtension | undefined =>
  feedTypes.get(value);

/** Render the registered options editor for a step type, if there is one. */
export const renderStepOptions = (props: StepOptionsProps): ReactNode => {
  const extension = stepOptions.get(props.stepType);
  return extension ? createElement(extension.component, props) : undefined;
};

export const getStepDefaults = (
  stepType: string,
): Record<string, unknown> | undefined => stepOptions.get(stepType)?.defaults;

export const getHeaderButtons = (): [string, ComponentType][] => [
  ...headerButtons.entries(),
];
