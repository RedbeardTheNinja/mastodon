import { defineMessages, useIntl } from 'react-intl';

import { ChartBarIcon, GearSixIcon } from '@phosphor-icons/react';

import { ColumnHeaderButton } from 'mastodon/components/column_header';
import { useIdentity } from 'mastodon/identity_context';
import { PERMISSION_MANAGE_USERS } from 'mastodon/permissions';

const messages = defineMessages({
  signals: {
    id: 'custom_feeds.signals_settings',
    defaultMessage: 'Algorithm signals',
  },
  adminSignals: {
    id: 'custom_feeds.admin_signals',
    defaultMessage: 'Admin: signals & feeds',
  },
});

// Extra Custom Feeds column header buttons, registered in extensions.local.ts.
export const SignalsHeaderButtons: React.FC = () => {
  const intl = useIntl();
  const { permissions } = useIdentity();
  const isAdmin =
    (permissions & PERMISSION_MANAGE_USERS) === PERMISSION_MANAGE_USERS;

  return (
    <>
      <ColumnHeaderButton
        as='link'
        to='/custom_feeds/signals'
        icon={GearSixIcon}
      >
        {intl.formatMessage(messages.signals)}
      </ColumnHeaderButton>
      {isAdmin && (
        <ColumnHeaderButton
          as='a'
          href='/admin/recommendation_signals'
          icon={ChartBarIcon}
        >
          {intl.formatMessage(messages.adminSignals)}
        </ColumnHeaderButton>
      )}
    </>
  );
};
