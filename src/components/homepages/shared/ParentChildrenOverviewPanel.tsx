import React from 'react';
import { pickText } from '../../../i18n/homepages';
import type { Child, Language } from '../../../types';

export function formatChildClassLabel(
  className: string | null | undefined,
  language: Language,
): string {
  const trimmed = (className ?? '').trim();
  if (trimmed.length > 0) return trimmed;
  return pickText(
    {
      ar: 'غير معيّن بقسم',
      fr: 'Non affecté',
      en: 'Unassigned',
      es: 'Sin asignar',
      de: 'Nicht zugewiesen',
      pt: 'Não atribuído',
    },
    language,
  );
}

export interface ParentChildrenOverviewPanelProps {
  linkedChildren: readonly Child[];
  activeChildId: string | null;
  language: Language;
  onClose: () => void;
  onSelectChild: (child: { id: string; classId?: string | null }) => void;
  onOpenClass: (child: { id: string; classId?: string | null }) => void;
  onOpenPickup: (child: { id: string; classId?: string | null }) => void;
}

export const ParentChildrenOverviewPanel: React.FC<ParentChildrenOverviewPanelProps> = ({
  linkedChildren,
  activeChildId,
  language,
  onClose,
  onSelectChild,
  onOpenClass,
  onOpenPickup,
}) => {
  if (linkedChildren.length === 0) return null;

  return (
    <section
      className="kh-info-panel mb-5 space-y-4"
      data-testid="parent-my-children-overview"
      aria-label={pickText({ ar: 'أطفالي', fr: 'Mes enfants', en: 'My Children', es: 'Mis hijos', de: 'Meine Kinder', pt: 'Os meus filhos' }, language)}
    >
      <div className="flex flex-wrap items-center justify-between gap-3 border-b border-slate-200/80 dark:border-zinc-800 pb-3">
        <div>
          <h2 className="kh-info-panel-title">
            {pickText(
              {
                ar: `أطفالي المرتبطون (${linkedChildren.length})`,
                fr: `Mes enfants liés (${linkedChildren.length})`,
                en: `My Linked Children (${linkedChildren.length})`,
                es: `Mis hijos vinculados (${linkedChildren.length})`,
                de: `Meine verknüpften Kinder (${linkedChildren.length})`,
                pt: `Os meus filhos associados (${linkedChildren.length})`,
              },
              language,
            )}
          </h2>
          <p className="kh-info-panel-body mt-0.5 text-xs">
            {pickText(
              {
                ar: 'اختر طفلاً لتحديث سياق القسم والاستلام المدرسي تلقائياً.',
                fr: 'Sélectionnez un enfant pour synchroniser automatiquement sa classe et sa sortie.',
                en: 'Select a child to synchronize active class and pickup context.',
                es: 'Selecciona un hijo para sincronizar su clase y recogida.',
                de: 'Wählen Sie ein Kind aus, um Klasse und Abholung zu synchronisieren.',
                pt: 'Selecione um filho para sincronizar a turma e a recolha.',
              },
              language,
            )}
          </p>
        </div>
        <button
          type="button"
          onClick={onClose}
          className="rounded-xl border border-slate-300 dark:border-zinc-700 px-3 py-1.5 text-xs font-bold hover:bg-slate-100 dark:hover:bg-zinc-900"
        >
          {pickText({ ar: 'إغلاق', fr: 'Fermer', en: 'Close', es: 'Cerrar', de: 'Schließen', pt: 'Fechar' }, language)}
        </button>
      </div>

      <div className="grid grid-cols-1 md:grid-cols-2 gap-3.5">
        {linkedChildren.map((child) => {
          const isSelected = activeChildId === child.id;
          const isAssigned = Boolean((child.classId ?? '').trim() && (child.className ?? '').trim());
          const classLabel = formatChildClassLabel(child.className, language);

          return (
            <div
              key={child.id}
              data-testid={`parent-child-card-${child.id}`}
              className={`rounded-2xl border p-4 transition ${
                isSelected
                  ? 'border-[#0D8AE8] bg-sky-500/5'
                  : 'border-slate-200 dark:border-zinc-800 bg-white/60 dark:bg-zinc-900/60'
              }`}
            >
              <div className="flex flex-wrap items-start justify-between gap-2">
                <div>
                  <div className="flex flex-wrap items-center gap-2">
                    {child.level && <span className="kh-info-chip">{child.level}</span>}
                    <span
                      className={`rounded-full px-2.5 py-0.5 text-[11px] font-extrabold ${
                        isAssigned
                          ? 'bg-emerald-500/15 text-emerald-700 dark:text-emerald-300'
                          : 'bg-amber-500/15 text-amber-800 dark:text-amber-300'
                      }`}
                    >
                      {classLabel}
                    </span>
                  </div>
                  <h3 className="mt-2 text-base font-black text-slate-900 dark:text-white">
                    👦 {child.fullName}
                  </h3>
                </div>

                <button
                  type="button"
                  onClick={() => onSelectChild(child)}
                  className={`rounded-xl px-3 py-1.5 text-xs font-extrabold ${
                    isSelected
                      ? 'bg-[#0D8AE8] text-white'
                      : 'border border-slate-300 dark:border-zinc-700 hover:bg-slate-100 dark:hover:bg-zinc-800'
                  }`}
                >
                  {isSelected
                    ? pickText({ ar: 'محدد حالياً', fr: 'Sélectionné', en: 'Selected', es: 'Seleccionado', de: 'Ausgewählt', pt: 'Selecionado' }, language)
                    : pickText({ ar: 'تحديد', fr: 'Sélectionner', en: 'Select', es: 'Seleccionar', de: 'Auswählen', pt: 'Selecionar' }, language)}
                </button>
              </div>

              {child.pickupAttendanceState && (
                <p className="mt-2.5 text-xs text-slate-600 dark:text-zinc-400" data-testid={`parent-child-attendance-${child.id}`}>
                  {pickText({ ar: 'حضور اليوم: ', fr: 'Présence du jour : ', en: 'Today’s attendance: ', es: 'Today’s attendance: ', de: 'Today’s attendance: ', pt: 'Today’s attendance: ' }, language)}
                  {pickText({
                    NOT_MARKED: { ar: 'غير مسجل', fr: 'Non enregistrée', en: 'Not marked', es: 'Not marked', de: 'Not marked', pt: 'Not marked' },
                    PRESENT: { ar: 'حاضر', fr: 'Présent', en: 'Present', es: 'Present', de: 'Present', pt: 'Present' },
                    LATE: { ar: 'متأخر', fr: 'En retard', en: 'Late', es: 'Late', de: 'Late', pt: 'Late' },
                    ABSENT: { ar: 'غائب', fr: 'Absent', en: 'Absent', es: 'Absent', de: 'Absent', pt: 'Absent' },
                    EXCUSED: { ar: 'غياب بعذر', fr: 'Absence justifiée', en: 'Excused', es: 'Excused', de: 'Excused', pt: 'Excused' },
                  }[child.pickupAttendanceState], language)}
                </p>
              )}
              {child.pickupScheduleState === 'AVAILABLE' && child.pickupOpensAt && child.pickupClosesAt && (
                <p className="mt-1 text-xs text-slate-500 dark:text-zinc-400">
                  {pickText({ ar: 'نافذة الخروج: ', fr: 'Sortie : ', en: 'Dismissal: ', es: 'Dismissal: ', de: 'Dismissal: ', pt: 'Dismissal: ' }, language)}
                  {child.pickupOpensAt.slice(0, 5)} – {child.pickupClosesAt.slice(0, 5)} · Africa/Tunis
                </p>
              )}

              {child.pickupAuthorizedNames.length > 0 && (
                <p className="mt-2.5 text-xs text-slate-600 dark:text-zinc-400">
                  {pickText(
                    {
                      ar: `المخولون بالاستلام: ${child.pickupAuthorizedNames.join('، ')}`,
                      fr: `Personnes autorisées à la sortie : ${child.pickupAuthorizedNames.join(', ')}`,
                      en: `Authorized pickup: ${child.pickupAuthorizedNames.join(', ')}`,
                      es: `Autorizados para recoger: ${child.pickupAuthorizedNames.join(', ')}`,
                      de: `Abholberechtigt: ${child.pickupAuthorizedNames.join(', ')}`,
                      pt: `Autorizados para recolha: ${child.pickupAuthorizedNames.join(', ')}`,
                    },
                    language,
                  )}
                </p>
              )}

              {!isAssigned && (
                <p className="mt-2 text-xs text-amber-800 dark:text-amber-300">
                  {pickText(
                    {
                      ar: 'التلميذ مسجل وبانتظار تعيينه في قسم من طرف الإدارة.',
                      fr: 'Élève inscrit, en attente d’affectation à une classe par l’administration.',
                      en: 'Student is enrolled and awaiting class placement by school administration.',
                      es: 'Alumno inscrito, pendiente de asignación de clase por la administración.',
                      de: 'Schüler ist eingeschrieben und wartet auf Klassenzuweisung.',
                      pt: 'Aluno inscrito, a aguardar atribuição de turma pela administração.',
                    },
                    language,
                  )}
                </p>
              )}

              <div className="mt-3 flex flex-wrap gap-2">
                <button
                  type="button"
                  disabled={!isAssigned}
                  onClick={() => onOpenClass(child)}
                  className="rounded-xl bg-sky-600 px-3 py-1.5 text-xs font-extrabold text-white disabled:cursor-not-allowed disabled:opacity-40"
                >
                  {pickText({ ar: 'فتح القسم', fr: 'Ouvrir la classe', en: 'Open Class', es: 'Abrir clase', de: 'Klasse öffnen', pt: 'Abrir turma' }, language)}
                </button>
                <button
                  type="button"
                  onClick={() => onOpenPickup(child)}
                  className="rounded-xl border border-slate-300 dark:border-zinc-700 px-3 py-1.5 text-xs font-extrabold hover:bg-slate-100 dark:hover:bg-zinc-800"
                >
                  {pickText({ ar: 'الاستلام المدرسي', fr: 'Sortie & Pickup', en: 'Pickup', es: 'Recogida', de: 'Abholung', pt: 'Recolha' }, language)}
                </button>
              </div>
            </div>
          );
        })}
      </div>
    </section>
  );
};
