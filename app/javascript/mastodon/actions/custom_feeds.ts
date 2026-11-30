import {
  apiGetCustomFeeds,
  apiCreateCustomFeed,
  apiUpdateCustomFeed,
  apiDeleteCustomFeed,
} from 'mastodon/api/custom_feeds';
import type {
  ApiCustomFeedConfigJSON,
  ApiCustomFeedStepInputJSON,
  CustomFeedType,
} from 'mastodon/api_types/custom_feeds';
import { createDataLoadingThunk } from 'mastodon/store/typed_functions';

export const fetchCustomFeeds = createDataLoadingThunk(
  'customFeeds/fetchAll',
  () => apiGetCustomFeeds(),
);

export const createCustomFeed = createDataLoadingThunk(
  'customFeeds/create',
  ({
    listId,
    feedType = 'standard',
    pullCadenceMinutes,
    steps,
  }: {
    listId: string;
    feedType?: CustomFeedType;
    pullCadenceMinutes?: number;
    steps: ApiCustomFeedStepInputJSON[];
  }) =>
    apiCreateCustomFeed({
      list_id: listId,
      feed_type: feedType,
      enabled: true,
      ...(pullCadenceMinutes !== undefined
        ? { pull_cadence_minutes: pullCadenceMinutes }
        : {}),
      steps,
    }),
);

export const updateCustomFeed = createDataLoadingThunk(
  'customFeeds/update',
  ({
    id,
    feed_type,
    enabled,
    pull_cadence_minutes,
    steps,
  }: {
    id: string;
    feed_type?: CustomFeedType;
    enabled?: boolean;
    pull_cadence_minutes?: number;
    steps?: ApiCustomFeedStepInputJSON[];
  }) =>
    apiUpdateCustomFeed(id, {
      ...(feed_type !== undefined ? { feed_type } : {}),
      ...(enabled !== undefined ? { enabled } : {}),
      ...(pull_cadence_minutes !== undefined ? { pull_cadence_minutes } : {}),
      ...(steps !== undefined ? { steps } : {}),
    }),
);

export const deleteCustomFeed = createDataLoadingThunk(
  'customFeeds/delete',
  ({ id }: { id: string }) => apiDeleteCustomFeed(id),
  (_data, { discardLoadData }) => discardLoadData,
);

export type { ApiCustomFeedConfigJSON };
