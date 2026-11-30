import { defineMessages, useIntl } from 'react-intl';

import { Link } from 'react-router-dom';

import AdminPanelIcon from '@/material-icons/400-24px/bar_chart_4_bars.svg?react';
import SettingsIcon from '@/material-icons/400-24px/settings.svg?react';
import { Icon } from 'mastodon/components/icon';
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
      <Link
        to='/custom_feeds/signals'
        className='column-header__button'
        title={intl.formatMessage(messages.signals)}
        aria-label={intl.formatMessage(messages.signals)}
      >
        <Icon id='settings' icon={SettingsIcon} />
      </Link>
      {isAdmin && (
        <a
          href='/admin/recommendation_signals'
          className='column-header__button'
          title={intl.formatMessage(messages.adminSignals)}
          aria-label={intl.formatMessage(messages.adminSignals)}
        >
          <Icon id='bar_chart' icon={AdminPanelIcon} />
        </a>
      )}
    </>
  );
};
