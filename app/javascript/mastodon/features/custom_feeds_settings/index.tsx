import { useCallback, useEffect, useState } from 'react';

import { defineMessages, useIntl, FormattedMessage } from 'react-intl';

import { PlusIcon } from '@phosphor-icons/react';
import { Helmet } from '@unhead/react/helmet';

import SquigglyArrow from '@/svg-icons/squiggly_arrow.svg?react';
import { fetchCustomFeeds } from 'mastodon/actions/custom_feeds';
import { fetchLists } from 'mastodon/actions/lists_typed';
import type { ApiCustomFeedConfigJSON } from 'mastodon/api_types/custom_feeds';
import { Column } from 'mastodon/components/column';
import {
  ColumnHeader,
  ColumnHeaderButton,
} from 'mastodon/components/column_header';
import ScrollableList from 'mastodon/components/scrollable_list';
import { useAppDispatch, useAppSelector } from 'mastodon/store';

import { CustomFeedCard } from './components/custom_feed_card';
import { CustomFeedForm } from './components/custom_feed_form';
import { getHeaderButtons } from './extensions';

import './extensions.local';
import './custom_feeds.scss';

const messages = defineMessages({
  heading: {
    id: 'custom_feeds.heading',
    defaultMessage: 'Custom Feeds',
  },
  addFeed: {
    id: 'custom_feeds.add_feed',
    defaultMessage: 'Add custom feed',
  },
});

const CustomFeedsSettings: React.FC<{ multiColumn?: boolean }> = ({
  multiColumn,
}) => {
  const dispatch = useAppDispatch();
  const intl = useIntl();
  const [adding, setAdding] = useState(false);

  const handleStartAdding = useCallback(() => {
    setAdding(true);
  }, []);
  const handleStopAdding = useCallback(() => {
    setAdding(false);
  }, []);

  const configs = useAppSelector((state) => {
    const map = state.customFeeds as unknown as {
      valueSeq: () => Iterable<ApiCustomFeedConfigJSON | null>;
      size: number;
    };
    return [...map.valueSeq()].filter(
      (c): c is ApiCustomFeedConfigJSON => c !== null,
    );
  });

  useEffect(() => {
    void dispatch(fetchLists());
    void dispatch(fetchCustomFeeds());
  }, [dispatch]);

  const emptyMessage = adding ? null : (
    <>
      <span>
        <FormattedMessage
          id='custom_feeds.no_feeds_yet'
          defaultMessage='No custom feeds yet.'
        />
        <br />
        <FormattedMessage
          id='custom_feeds.no_feeds_hint'
          defaultMessage='Create one to filter your feed using a list.'
        />
      </span>
      <SquigglyArrow className='empty-column-indicator__arrow' />
    </>
  );

  return (
    <Column
      bindToDocument={!multiColumn}
      label={intl.formatMessage(messages.heading)}
    >
      <ColumnHeader
        title={intl.formatMessage(messages.heading)}
        extraButtons={
          <>
            {getHeaderButtons().map(([key, HeaderButton]) => (
              <HeaderButton key={key} />
            ))}
            {!adding && (
              <ColumnHeaderButton
                showTextOnDesktop
                variant='solid'
                color='accent'
                icon={PlusIcon}
                onClick={handleStartAdding}
              >
                {intl.formatMessage(messages.addFeed)}
              </ColumnHeaderButton>
            )}
          </>
        }
      />

      <ScrollableList
        scrollKey='custom_feeds'
        emptyMessage={emptyMessage}
        bindToDocument={!multiColumn}
        prepend={
          adding && (
            <div className='custom-feed-new'>
              <CustomFeedForm onClose={handleStopAdding} />
            </div>
          )
        }
        alwaysPrepend={adding}
      >
        {configs.map((config) => (
          <CustomFeedCard key={config.id} config={config} />
        ))}
      </ScrollableList>

      <Helmet>
        <title>{intl.formatMessage(messages.heading)}</title>
        <meta name='robots' content='noindex' />
      </Helmet>
    </Column>
  );
};

// eslint-disable-next-line import/no-default-export
export default CustomFeedsSettings;
