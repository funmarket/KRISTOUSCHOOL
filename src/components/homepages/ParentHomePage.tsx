import React, { useEffect, useState } from 'react';
import { useApp } from '../../context/AppContext';
import { HomePageHeader } from './shared/HomePageHeader';
import { HomeShortcutCard } from './shared/HomeShortcutCard';
import { HomeCardGrid } from './shared/HomeCardGrid';
import { EmptyFeatureState } from './shared/EmptyFeatureState';
import { HOMEPAGE_BADGE_LABELS, HOMEPAGE_COMMON_TEXT, pickText } from '../../i18n/homepages';
import { countUnreadThreads } from '../../lib/schoolContent';
import {
  formatChildClassLabel,
  ParentChildrenOverviewPanel,
} from './shared/ParentChildrenOverviewPanel';

export { formatChildClassLabel };

export interface ParentHomePageProps {
  setActiveTab: (tab: string) => void;
  onNavigateToSubTab?: (tab: 'community' | 'directory', subTab: string) => void;
}

export function resolveParentLinkedChildren<T extends { id: string }>(
  user: { linkedChildrenIds?: string[] } | null | undefined,
  allChildren: readonly T[],
): T[] {
  if (!user?.linkedChildrenIds || user.linkedChildrenIds.length === 0) {
    return [];
  }
  return allChildren.filter((child) => user.linkedChildrenIds?.includes(child.id));
}

export const ParentHomePage: React.FC<ParentHomePageProps> = ({
  setActiveTab,
  onNavigateToSubTab,
}) => {
  const {
    language,
    currentUser,
    childrenList,
    selectedChildId,
    setSelectedChildId,
    selectedClassId,
    setSelectedClassId,
    messages,
    messagesStatus,
  } = useApp();
  const unreadMessagesCount = countUnreadThreads(messages, messagesStatus);

  // Strictly scope linked children to the authenticated parent's server-verified linkedChildrenIds.
  // Never fall back to MOCK_CHILDREN or unlinked child records.
  const linkedChildren = resolveParentLinkedChildren(currentUser, childrenList);

  const [showChildrenOverview, setShowChildrenOverview] = useState(false);

  const activeChild =
    linkedChildren.find((c) => c.id === selectedChildId) || linkedChildren[0] || null;

  const selectChildAndSyncClass = React.useCallback(
    (child: { id: string; classId?: string | null }) => {
      setSelectedChildId(child.id);
      const nextClassId = (child.classId ?? '').trim();
      if (selectedClassId !== nextClassId) {
        setSelectedClassId(nextClassId);
      }
    },
    [selectedClassId, setSelectedChildId, setSelectedClassId],
  );

  useEffect(() => {
    if (linkedChildren.length === 0) return;
    const matched = linkedChildren.find((c) => c.id === selectedChildId);
    if (!matched) {
      selectChildAndSyncClass(linkedChildren[0]);
      return;
    }
    const expectedClassId = (matched.classId ?? '').trim();
    if (selectedClassId !== expectedClassId) {
      setSelectedClassId(expectedClassId);
    }
  }, [linkedChildren, selectedChildId, selectedClassId, selectChildAndSyncClass, setSelectedClassId]);

  const openCommunitySubTab = (subTab: string) => {
    if (onNavigateToSubTab) {
      onNavigateToSubTab('community', subTab);
    } else {
      setActiveTab('community');
    }
  };

  const openDirectorySubTab = (subTab: string) => {
    if (onNavigateToSubTab) {
      onNavigateToSubTab('directory', subTab);
    } else {
      setActiveTab('directory');
    }
  };

  const openActionLabel = pickText(HOMEPAGE_COMMON_TEXT.openAction, language);

  return (
    <div className="kh-role-page" data-testid="homepage-PARENT_HOME">
      <HomePageHeader
        badgeText={pickText(HOMEPAGE_BADGE_LABELS.PARENT_HOME, language)}
        title={pickText(HOMEPAGE_COMMON_TEXT.mainHeadline, language)}
        subtitle={pickText(
          {
            ar: 'تابع أطفالك، الواجبات، الملاحظات، الاستلام المدرسي، وقائمة الطعام من مكان واحد.',
            fr: 'Suivez vos enfants, les devoirs, les notes aux enseignants, la sortie sécurisée et la cantine.',
            en: 'Follow your linked children, classwork, parent notes, secure pickup, and school services.',
            es: 'Sigue a tus hijos, deberes, notas de padres, recogida segura y servicios escolares desde un solo lugar.',
            de: 'Verfolgen Sie Ihre Kinder, Hausaufgaben, Elternhinweise, sichere Abholung und Schuldienste an einem Ort.',
            pt: 'Acompanhe os seus filhos, trabalhos, notas dos pais, recolha segura e serviços escolares num só lugar.',
          },
          language,
        )}
      >
        {linkedChildren.length > 1 && (
          <div className="kh-selector-bar" aria-label="Select child">
            {linkedChildren.map((child) => {
              const isSelected = activeChild?.id === child.id;
              const classLabel = formatChildClassLabel(child.className, language);
              return (
                <button
                  key={child.id}
                  type="button"
                  onClick={() => selectChildAndSyncClass(child)}
                  className={`kh-selector-pill ${isSelected ? 'kh-selector-pill-active' : ''}`}
                >
                  👦 {child.fullName} • {classLabel}
                </button>
              );
            })}
          </div>
        )}
      </HomePageHeader>

      {/* Honest empty state when an approved parent has no linked children yet */}
      {linkedChildren.length === 0 && (
        <EmptyFeatureState
          state="AVAILABLE_READ_ONLY"
          title={pickText(
            {
              ar: 'لا يوجد أطفال مرتبطون بحسابك حالياً',
              fr: 'Aucun enfant lié à votre compte pour le moment',
              en: 'No linked children assigned yet',
              es: 'Aún no hay hijos vinculados a tu cuenta',
              de: 'Noch keine verknüpften Kinder zugewiesen',
              pt: 'Ainda não há filhos associados à sua conta',
            },
            language,
          )}
          description={pickText(
            {
              ar: 'يرجى التواصل مع إدارة مدرسة كريستو أو تقديم ملف تسجيل لربط حسابك بملف طفلك الدراسي.',
              fr: 'Veuillez contacter l’administration KRISTOU ou soumettre un dossier d’inscription pour lier votre enfant.',
              en: 'Please contact KRISTOU School administration or submit a registration application to link your child to your parent account.',
              es: 'Contacta con la administración de KRISTOU School o presenta una solicitud de inscripción para vincular a tu hijo.',
              de: 'Bitte wenden Sie sich an die Verwaltung der KRISTOU School oder reichen Sie eine Anmeldung ein, um Ihr Kind zu verknüpfen.',
              pt: 'Contacte a administração da KRISTOU School ou submeta um pedido de inscrição para associar o seu filho à sua conta.',
            },
            language,
          )}
          actionLabel={pickText(
            {
              ar: 'فتح بوابة التسجيل',
              fr: 'Ouvrir les inscriptions',
              en: 'Open Registration',
              es: 'Abrir inscripciones',
              de: 'Anmeldung öffnen',
              pt: 'Abrir inscrições',
            },
            language,
          )}
          onAction={() => setActiveTab('registration')}
        />
      )}

      {/* Dedicated "My Children" overview panel showing all linked children */}
      {showChildrenOverview && (
        <ParentChildrenOverviewPanel
          linkedChildren={linkedChildren}
          activeChildId={activeChild?.id ?? null}
          language={language}
          onClose={() => setShowChildrenOverview(false)}
          onSelectChild={selectChildAndSyncClass}
          onOpenClass={(child) => {
            selectChildAndSyncClass(child);
            openCommunitySubTab('announcements');
          }}
          onOpenPickup={(child) => {
            selectChildAndSyncClass(child);
            setActiveTab('pickup');
          }}
        />
      )}

      {/* 12 Primary Cards matching Screenshot 3 (PARENT HOME) and Section 6.2 */}
      <HomeCardGrid ariaLabel="Parent shortcuts">
        <HomeShortcutCard
          id="parent-my-children"
          title={pickText({ ar: 'أطفالي', fr: 'Mes enfants', en: 'My Children', es: 'Mis hijos', de: 'Meine Kinder', pt: 'Os meus filhos' }, language)}
          actionLabel={openActionLabel}
          statusBadge={linkedChildren.length > 0 ? String(linkedChildren.length) : undefined}
          icon="👦"
          tone="orange"
          onClick={() => setShowChildrenOverview((prev) => !prev)}
        />

        <HomeShortcutCard
          id="parent-my-classes"
          title={pickText({ ar: 'أقسامي', fr: 'Mes classes', en: 'My Classes', es: 'Mis clases', de: 'Meine Klassen', pt: 'As minhas turmas' }, language)}
          actionLabel={openActionLabel}
          icon="🏫"
          tone="blue"
          onClick={() => openCommunitySubTab('announcements')}
        />

        <HomeShortcutCard
          id="parent-homework"
          title={pickText(
            { ar: 'الواجبات والعمل الفصلي', fr: 'Devoirs & Travaux', en: 'Homework & Classwork', es: 'Deberes y tareas', de: 'Hausaufgaben & Aufgaben', pt: 'Trabalhos de casa e aula' },
            language,
          )}
          actionLabel={openActionLabel}
          icon="📚"
          tone="green"
          onClick={() => openCommunitySubTab('homework')}
        />

        <HomeShortcutCard
          id="parent-calendar"
          title={pickText({ ar: 'الروزنامة', fr: 'Calendrier', en: 'Calendar', es: 'Calendario', de: 'Kalender', pt: 'Calendário' }, language)}
          actionLabel={openActionLabel}
          icon="📅"
          tone="yellow"
          onClick={() => openCommunitySubTab('calendar')}
        />

        <HomeShortcutCard
          id="parent-messages"
          title={pickText({ ar: 'الرسائل', fr: 'Messages', en: 'Messages', es: 'Mensajes', de: 'Nachrichten', pt: 'Mensagens' }, language)}
          actionLabel={openActionLabel}
          statusBadge={unreadMessagesCount > 0 ? String(unreadMessagesCount) : undefined}
          icon="💬"
          tone="purple"
          onClick={() => setActiveTab('messages')}
        />

        <HomeShortcutCard
          id="parent-notes"
          title={pickText(
            { ar: 'ملاحظات الأولياء', fr: 'Notes des parents', en: 'Parent Notes', es: 'Notas de los padres', de: 'Elternhinweise', pt: 'Notas dos pais' },
            language,
          )}
          actionLabel={openActionLabel}
          icon="✉️"
          tone="red"
          onClick={() => setActiveTab('notes')}
        />

        <HomeShortcutCard
          id="parent-pickup"
          title={pickText({ ar: 'الاستلام المدرسي', fr: 'Sortie & Pickup', en: 'Pickup', es: 'Recogida', de: 'Abholung', pt: 'Recolha' }, language)}
          actionLabel={openActionLabel}
          icon="🚸"
          tone="teal"
          onClick={() => setActiveTab('pickup')}
        />

        <HomeShortcutCard
          id="parent-food-menu"
          title={pickText({ ar: 'قائمة الطعام', fr: 'Menu de la cantine', en: 'Food Menu', es: 'Menú del comedor', de: 'Speiseplan', pt: 'Ementa da cantina' }, language)}
          actionLabel={openActionLabel}
          icon="🍽️"
          tone="yellow"
          onClick={() => setActiveTab('foodMenu')}
        />

        <HomeShortcutCard
          id="parent-teachers"
          title={pickText({ ar: 'المربون', fr: 'Enseignants', en: 'Teachers', es: 'Docentes', de: 'Lehrkräfte', pt: 'Docentes' }, language)}
          actionLabel={openActionLabel}
          icon="👩‍🏫"
          tone="blue"
          onClick={() => openDirectorySubTab('teachers')}
        />

        <HomeShortcutCard
          id="parent-administration"
          title={pickText({ ar: 'الإدارة', fr: 'Administration', en: 'Administration', es: 'Administración', de: 'Verwaltung', pt: 'Administração' }, language)}
          actionLabel={openActionLabel}
          icon="🏛️"
          tone="slate"
          onClick={() => openDirectorySubTab('admin')}
        />

        <HomeShortcutCard
          id="parent-registration"
          title={pickText({ ar: 'التسجيل', fr: 'Inscription', en: 'Registration', es: 'Inscripción', de: 'Anmeldung', pt: 'Inscrição' }, language)}
          actionLabel={openActionLabel}
          icon="📋"
          tone="orange"
          onClick={() => setActiveTab('registration')}
        />

        <HomeShortcutCard
          id="parent-gallery"
          title={pickText({ ar: 'معرض الصور', fr: 'Galerie', en: 'Gallery', es: 'Galería', de: 'Galerie', pt: 'Galeria' }, language)}
          actionLabel={openActionLabel}
          icon="🖼️"
          tone="purple"
          onClick={() => openCommunitySubTab('gallery')}
        />
      </HomeCardGrid>
    </div>
  );
};
