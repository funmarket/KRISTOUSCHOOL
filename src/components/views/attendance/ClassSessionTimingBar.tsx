import React from 'react';
import { AlertCircle, Clock, RotateCcw } from 'lucide-react';
import { pickText } from '../../../i18n/homepages';
import {
  formatClassTimingWindowDisplay,
  type ClassSessionTiming,
} from '../../../lib/domains/attendance';
import type { BackendOpStatus, Language } from '../../../types';
import type { ClassTimingFeedback } from './useClassSessionTiming';

export interface ClassSessionTimingBarProps {
  timing: ClassSessionTiming | null;
  status: BackendOpStatus | 'LOADING' | 'IDLE';
  isToday: boolean;
  isAdjusting: boolean;
  isSavingRegister?: boolean;
  errorMessage: string | null;
  feedback: ClassTimingFeedback | null;
  language: Language;
  onExtend15m: () => void;
  onExtend1h: () => void;
  onReset: () => void;
  onRetry: () => void;
}

const LOCALE_BY_LANG: Record<Language, string> = {
  ar: 'ar-TN',
  fr: 'fr-TN',
  en: 'en-GB',
  es: 'es-ES',
  de: 'de-DE',
  pt: 'pt-PT',
};

export const ClassSessionTimingBar: React.FC<ClassSessionTimingBarProps> = ({
  timing,
  status,
  isToday,
  isAdjusting,
  isSavingRegister = false,
  errorMessage,
  feedback,
  language,
  onExtend15m,
  onExtend1h,
  onReset,
  onRetry,
}) => {
  if (status === 'IDLE') return null;

  const display = timing
    ? formatClassTimingWindowDisplay(timing, { locale: LOCALE_BY_LANG[language] ?? 'en-GB' })
    : null;
  const controlsDisabled =
    !timing || !timing.hasBaseSchedule || isAdjusting || isSavingRegister;

  return (
    <section
      data-testid="class-session-timing-bar"
      className="rounded-3xl border border-slate-200 dark:border-zinc-800 bg-white dark:bg-[#111111] p-4 space-y-3"
    >
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="space-y-1 min-w-0">
          <div className="flex flex-wrap items-center gap-2">
            <span className="inline-flex items-center gap-1.5 text-[11px] font-extrabold uppercase tracking-wider text-slate-500 dark:text-zinc-400">
              <Clock className="w-3.5 h-3.5 text-blue-600 dark:text-blue-400" />
              <span>
                {pickText(
                  {
                    ar: 'نافذة الحصة والاستلام',
                    fr: 'Horaire de séance & sortie',
                    en: 'Session & Pickup Window',
                    es: 'Horario de sesión y recogida',
                    de: 'Unterrichts- & Abholfenster',
                    pt: 'Horário da sessão e recolha',
                  },
                  language,
                )}
              </span>
            </span>

            {timing?.hasOverride && timing.deltaMinutesTotal > 0 && (
              <span
                data-testid="class-timing-override-badge"
                className="rounded-lg border border-blue-200 dark:border-blue-800 bg-blue-50 dark:bg-blue-950/40 px-2 py-0.5 text-[11px] font-mono font-extrabold text-blue-700 dark:text-blue-300"
              >
                +{timing.deltaMinutesTotal}m
              </span>
            )}
          </div>

          {status === 'LOADING' && !timing && (
            <p className="text-xs font-semibold text-slate-500 dark:text-zinc-400">
              {pickText(
                {
                  ar: 'جارٍ قراءة توقيت القسم...',
                  fr: 'Chargement de l’horaire de classe...',
                  en: 'Loading class session schedule...',
                  es: 'Cargando horario de la clase...',
                  de: 'Klassenzeitplan wird geladen...',
                  pt: 'A carregar o horário da turma...',
                },
                language,
              )}
            </p>
          )}

          {timing && timing.hasBaseSchedule && display && (
            <div className="flex flex-wrap items-center gap-x-3 gap-y-1 text-xs">
              <span
                data-testid="class-timing-tunis-window"
                className="font-mono font-extrabold tabular-nums text-slate-900 dark:text-white"
              >
                {display.tunisWindow} ({timing.timezone})
              </span>
              {display.isDifferentTimezone && display.deviceWindow && (
                <span
                  data-testid="class-timing-device-tz"
                  className="text-[11px] font-mono text-slate-500 dark:text-zinc-400"
                >
                  {pickText(
                    {
                      ar: 'بتوقيت جهازك:',
                      fr: 'Votre heure locale :',
                      en: 'Your device:',
                      es: 'Tu hora local:',
                      de: 'Ihre Ortszeit:',
                      pt: 'Sua hora local:',
                    },
                    language,
                  )}{' '}
                  {display.deviceWindow} ({display.deviceTimeZone})
                </span>
              )}
              {timing.hasOverride && display.baseTunisWindow && (
                <span className="text-[11px] text-slate-500 dark:text-zinc-400 font-mono">
                  {pickText(
                    {
                      ar: 'الأساسي:',
                      fr: 'Base :',
                      en: 'Base:',
                      es: 'Base:',
                      de: 'Basis:',
                      pt: 'Base:',
                    },
                    language,
                  )}{' '}
                  {display.baseTunisWindow}
                </span>
              )}
            </div>
          )}

          {timing && !timing.hasBaseSchedule && (
            <p
              data-testid="class-timing-unconfigured"
              className="text-xs font-semibold text-amber-700 dark:text-amber-300"
            >
              {pickText(
                {
                  ar: 'لا يوجد جدول خروج مبرمج لهذا القسم في هذا اليوم.',
                  fr: 'Aucun horaire de sortie n’est configuré pour cette classe à cette date.',
                  en: 'No dismissal schedule configured for this class on this date.',
                  es: 'No hay horario de salida configurado para esta clase en esta fecha.',
                  de: 'Für diese Klasse ist an diesem Datum kein Abholplan hinterlegt.',
                  pt: 'Não existe horário de saída configurado para esta turma nesta data.',
                },
                language,
              )}
            </p>
          )}
        </div>

        {isToday ? (
          <div className="flex flex-wrap items-center gap-2">
            <button
              type="button"
              data-testid="class-timing-plus-15-btn"
              disabled={controlsDisabled}
              onClick={onExtend15m}
              className="min-h-[38px] rounded-xl border border-slate-300 dark:border-zinc-700 bg-slate-50 dark:bg-zinc-900 hover:bg-slate-100 dark:hover:bg-zinc-800 px-3 py-1.5 text-xs font-extrabold text-slate-800 dark:text-zinc-100 disabled:opacity-45"
            >
              +15 min
            </button>
            <button
              type="button"
              data-testid="class-timing-plus-60-btn"
              disabled={controlsDisabled}
              onClick={onExtend1h}
              className="min-h-[38px] rounded-xl border border-slate-300 dark:border-zinc-700 bg-slate-50 dark:bg-zinc-900 hover:bg-slate-100 dark:hover:bg-zinc-800 px-3 py-1.5 text-xs font-extrabold text-slate-800 dark:text-zinc-100 disabled:opacity-45"
            >
              +1 hour
            </button>
            <button
              type="button"
              data-testid="class-timing-reset-btn"
              disabled={controlsDisabled || !timing?.hasOverride}
              onClick={onReset}
              className="min-h-[38px] inline-flex items-center gap-1 rounded-xl border border-slate-200 dark:border-zinc-800 bg-white dark:bg-[#111111] hover:bg-slate-50 dark:hover:bg-zinc-900 px-3 py-1.5 text-xs font-bold text-slate-600 dark:text-zinc-300 disabled:opacity-45"
            >
              <RotateCcw className="w-3.5 h-3.5" />
              <span>
                {pickText(
                  {
                    ar: 'إعادة ضبط',
                    fr: 'Réinitialiser',
                    en: 'Reset',
                    es: 'Restablecer',
                    de: 'Zurücksetzen',
                    pt: 'Repor',
                  },
                  language,
                )}
              </span>
            </button>
          </div>
        ) : (
          <span
            data-testid="class-timing-past-readonly"
            className="text-[11px] font-semibold text-slate-500 dark:text-zinc-400"
          >
            {pickText(
              {
                ar: 'تاريخ سابق — التمديد متاح لليوم فقط',
                fr: 'Date passée — ajustement réservé au jour même',
                en: 'Past date — timing controls apply to today only',
                es: 'Fecha pasada — los ajustes aplican solo hoy',
                de: 'Vergangenes Datum — Anpassung nur für heute',
                pt: 'Data passada — ajustes disponíveis apenas hoje',
              },
              language,
            )}
          </span>
        )}
      </div>

      {status !== 'READY' && status !== 'LOADING' && errorMessage && (
        <div
          data-testid="class-timing-error"
          role="alert"
          className="rounded-2xl border border-amber-200 dark:border-amber-900 bg-amber-50 dark:bg-amber-950/30 px-3.5 py-2.5 flex flex-wrap items-center justify-between gap-2 text-xs text-amber-800 dark:text-amber-300"
        >
          <span className="flex items-center gap-2 font-semibold">
            <AlertCircle className="w-4 h-4 shrink-0" />
            <span>{errorMessage}</span>
          </span>
          {status === 'ERROR' && (
            <button
              type="button"
              onClick={onRetry}
              className="rounded-lg bg-amber-700 hover:bg-amber-800 px-2.5 py-1 text-[11px] font-bold text-white"
            >
              {pickText(
                { ar: 'إعادة المحاولة', fr: 'Réessayer', en: 'Retry', es: 'Reintentar', de: 'Erneut versuchen', pt: 'Tentar novamente' },
                language,
              )}
            </button>
          )}
        </div>
      )}

      {feedback && (
        <div
          data-testid="class-timing-feedback"
          role="status"
          className={`rounded-2xl border px-3.5 py-2 text-xs font-semibold ${
            feedback.type === 'success'
              ? 'border-emerald-200 dark:border-emerald-900 bg-emerald-50 dark:bg-emerald-950/30 text-emerald-800 dark:text-emerald-300'
              : feedback.type === 'warning'
              ? 'border-amber-200 dark:border-amber-900 bg-amber-50 dark:bg-amber-950/30 text-amber-800 dark:text-amber-300'
              : 'border-red-200 dark:border-red-900 bg-red-50 dark:bg-red-950/30 text-red-700 dark:text-red-300'
          }`}
        >
          {feedback.text}
        </div>
      )}
    </section>
  );
};
