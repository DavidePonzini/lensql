import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Modal } from 'react-bootstrap';
import LearningStatsAll from '../../components/learningStats/LearningStatsAll';

export default function UserLearningStats() {
    const { t } = useTranslation();
    const [username, setUsername] = useState('');
    const [selection, setSelection] = useState(null);
    const key = 'pages.admin.learning_stats';

    function submit(event) {
        event.preventDefault();
        const target = username.trim();
        if (target) {
            setSelection(target);
        }
    }

    return (
        <section className="mt-4">
            <h2>{t(`${key}.title`)}</h2>
            <form onSubmit={submit} className="row g-3 align-items-end">
                <div className="col-md-6">
                    <label htmlFor="stats-username" className="form-label">{t('pages.admin.add_user.username_label')}</label>
                    <input
                        id="stats-username"
                        className="form-control"
                        value={username}
                        onChange={event => setUsername(event.target.value)}
                        required
                    />
                </div>
                <div className="col-md-auto">
                    <button type="submit" className="btn btn-primary" disabled={!username.trim()}>
                        {t(`${key}.submit`)}
                    </button>
                </div>
            </form>
            {selection && (
                <Modal show fullscreen animation={false} onHide={() => setSelection(null)} aria-labelledby="admin-stats-title">
                    <Modal.Header closeButton closeLabel={t('components.buttons.modal.close')}>
                        <Modal.Title as="h2" id="admin-stats-title">
                            {t(`${key}.user_title`, { username: selection })}
                        </Modal.Title>
                    </Modal.Header>
                    <Modal.Body>
                        <LearningStatsAll username={selection} />
                    </Modal.Body>
                </Modal>
            )}
        </section>
    );
}
