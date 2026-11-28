import { useCallback, useEffect, useRef, useState } from 'react';
import { pickText } from '../../../i18n/homepages';
import { getTunisTodayIsoDate, isValidIsoDate } from '../../../lib/attendance/dateUtils';
import {
  adjustClassSessionTiming,
  fetchClassSessionTiming,
  type ClassSessionTiming,
  type ClassSessionTimingDelta,
} from '../../../lib/domains/attendance';
import type { BackendOpStatus, Language } from '../../../types';

export interface ClassTimingFeedback {
  type: 'success' | 'warning' | 'error';
  text: string;
}

export interface UseClassSessionTimingAdapters {
  fetchTiming?: typeof fetchClassSessionTiming;
  adjustTiming?: typeof adjustClassSessionTiming;
  createRequestId?: () => string;
  getTodayIso?: () => string;
}

export interface UseClassSessionTimingParams {
  activeClassId: string;
  schoolDate: string;
  canManageTiming: boolean;
  language: Language;
  onTimingAdjusted?: () => void;
  adapters?: UseClassSessionTimingAdapters;
}

interface ScopedTimingState {
  classId: string;
  schoolDate: string;
  status: BackendOpStatus | 'LOADING' | 'IDLE';
  data: ClassSessionTiming | null;
  errorCode: string | null;
  errorMessage: string | null;
}

function generateUuidV4(): string {
  if (typeof globalThis.crypto?.randomUUID === 'function') {
    return globalThis.crypto.randomUUID();
  }
  const bytes = new Uint8Array(16);
  if (typeof globalThis.crypto?.getRandomValues === 'function') {
    globalThis.crypto.getRandomValues(bytes);
  } else {
    for (let i = 0; i < 16; i += 1) bytes[i] = Math.floor(Math.random() * 256);
  }
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  const hex = Array.from(bytes, (b) => b.toString(16).padStart(2, '0')).join('');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
}

export function useClassSessionTiming({
  activeClassId,
  schoolDate,
  canManageTiming,
  language,
  onTimingAdjusted,
  adapters,
}: UseClassSessionTimingParams) {
  const adaptersRef = useRef(adapters);
  adaptersRef.current = adapters;
  const getToday = adaptersRef.current?.getTodayIso ?? getTunisTodayIsoDate;

  const isToday = isValidIsoDate(schoolDate) && schoolDate === getToday();

  const [state, setState] = useState<ScopedTimingState>({
    classId: activeClassId,
    schoolDate,
    status: 'IDLE',
    data: null,
    errorCode: null,
    errorMessage: null,
  });
  const [isAdjusting, setIsAdjusting] = useState<boolean>(false);
  const [feedback, setFeedback] = useState<ClassTimingFeedback | null>(null);

  const mountedRef = useRef<boolean>(true);
  const reqSeqRef = useRef<number>(0);
  const inFlightAdjustRef = useRef<boolean>(false);
  const scopeRef = useRef({ activeClassId, schoolDate, canManageTiming });
  scopeRef.current = { activeClassId, schoolDate, canManageTiming };

  useEffect(() => {
    mountedRef.current = true;
    return () => {
      mountedRef.current = false;
      reqSeqRef.current += 1;
    };
  }, []);

  const loadTiming = useCallback(async () => {
    const origin = { ...scopeRef.current };
    const seq = ++reqSeqRef.current;

    if (!origin.canManageTiming || !origin.activeClassId || !isValidIsoDate(origin.schoolDate)) {
      setState({
        classId: origin.activeClassId,
        schoolDate: origin.schoolDate,
        status: 'IDLE',
        data: null,
        errorCode: null,
        errorMessage: null,
      });
      return;
    }

    setState((prev) => ({
      classId: origin.activeClassId,
      schoolDate: origin.schoolDate,
      status: 'LOADING',
      data:
        prev.classId === origin.activeClassId && prev.schoolDate === origin.schoolDate
          ? prev.data
          : null,
      errorCode: null,
      errorMessage: null,
    }));

    const fetchFn = adaptersRef.current?.fetchTiming ?? fetchClassSessionTiming;
    const res = await fetchFn(origin.activeClassId, origin.schoolDate, { language });
    const cur = scopeRef.current;
    if (
      !mountedRef.current ||
      seq !== reqSeqRef.current ||
      cur.activeClassId !== origin.activeClassId ||
      cur.schoolDate !== origin.schoolDate ||
      cur.canManageTiming !== origin.canManageTiming
    ) {
      return;
    }

    if (!res.ok || !res.data) {
      setState({
        classId: origin.activeClassId,
        schoolDate: origin.schoolDate,
        status: res.status,
        data: null,
        errorCode: res.errorCode ?? null,
        errorMessage: res.errorMessage ?? res.errorCode ?? null,
      });
      return;
    }

    setState({
      classId: origin.activeClassId,
      schoolDate: origin.schoolDate,
      status: 'READY',
      data: res.data,
      errorCode: null,
      errorMessage: null,
    });
  }, [language]);

  useEffect(() => {
    setFeedback(null);
    void loadTiming();
  }, [activeClassId, schoolDate, canManageTiming, loadTiming]);

  const isScopeSynced =
    state.classId === activeClassId && state.schoolDate === schoolDate;
  const visibleTiming = isScopeSynced && state.status === 'READY' ? state.data : null;

  const adjustTiming = useCallback(
    async (deltaMinutes: ClassSessionTimingDelta) => {
      if (
        inFlightAdjustRef.current ||
        !canManageTiming ||
        !isToday ||
        !visibleTiming ||
        !visibleTiming.hasBaseSchedule
      ) {
        return;
      }

      const origin = { classId: visibleTiming.classId, schoolDate: visibleTiming.schoolDate };
      inFlightAdjustRef.current = true;
      setIsAdjusting(true);
      setFeedback(null);

      try {
        const adjustFn = adaptersRef.current?.adjustTiming ?? adjustClassSessionTiming;
        const makeRequestId = adaptersRef.current?.createRequestId ?? generateUuidV4;
        const res = await adjustFn({
          classId: origin.classId,
          deltaMinutes,
          expectedVersion: visibleTiming.version,
          requestId: makeRequestId(),
          schoolDate: origin.schoolDate,
          language,
        });

        const cur = scopeRef.current;
        if (
          !mountedRef.current ||
          cur.activeClassId !== origin.classId ||
          cur.schoolDate !== origin.schoolDate
        ) {
          return;
        }

        if (!res.ok || !res.data) {
          if (res.errorCode === 'version_conflict') {
            setFeedback({
              type: 'warning',
              text:
                res.errorMessage ||
                pickText(
                  {
                    ar: 'تم تحديث توقيت القسم في جلسة أخرى. جارٍ تحميل أحدث نسخة...',
                    fr: 'L’horaire a changé ailleurs. Rechargement de la dernière version...',
                    en: 'Timing changed elsewhere. Reloaded latest server schedule.',
                    es: 'El horario cambió en otra sesión. Recargando última versión...',
                    de: 'Sitzungszeit anderweitig geändert. Aktueller Stand wird geladen...',
                    pt: 'O horário mudou noutra sessão. A recarregar a última versão...',
                  },
                  language,
                ),
            });
            void loadTiming();
            return;
          }

          setFeedback({
            type: 'error',
            text:
              res.errorMessage ||
              pickText(
                {
                  ar: 'تعذر تحديث توقيت الخروج.',
                  fr: 'Impossible de modifier l’horaire de sortie.',
                  en: 'Could not update session pickup timing.',
                  es: 'No se pudo actualizar el horario de salida.',
                  de: 'Abholzeit konnte nicht aktualisiert werden.',
                  pt: 'Não foi possível atualizar o horário de recolha.',
                },
                language,
              ),
          });
          return;
        }

        reqSeqRef.current += 1;
        setState({
          classId: origin.classId,
          schoolDate: origin.schoolDate,
          status: 'READY',
          data: res.data,
          errorCode: null,
          errorMessage: null,
        });
        setFeedback({
          type: 'success',
          text:
            deltaMinutes === 0
              ? pickText(
                  {
                    ar: 'تمت إعادة التوقيت إلى الجدول الأساسي.',
                    fr: 'Horaire réinitialisé sur le créneau de base.',
                    en: 'Session timing reset to base dismissal schedule.',
                    es: 'Horario restablecido al programa base.',
                    de: 'Sitzungszeit auf den Basisplan zurückgesetzt.',
                    pt: 'Horário reposto para o plano base.',
                  },
                  language,
                )
              : pickText(
                  {
                    ar: `تم تمديد نافذة الخروج (+${deltaMinutes} دقيقة).`,
                    fr: `Fenêtre de sortie prolongée (+${deltaMinutes} min).`,
                    en: `Session pickup window extended (+${deltaMinutes} min).`,
                    es: `Ventana de salida ampliada (+${deltaMinutes} min).`,
                    de: `Abholfenster verlängert (+${deltaMinutes} Min.).`,
                    pt: `Janela de recolha prolongada (+${deltaMinutes} min).`,
                  },
                  language,
                ),
        });
        onTimingAdjusted?.();
      } finally {
        inFlightAdjustRef.current = false;
        if (mountedRef.current) setIsAdjusting(false);
      }
    },
    [canManageTiming, isToday, language, loadTiming, onTimingAdjusted, visibleTiming],
  );

  return {
    timing: visibleTiming,
    status: isScopeSynced ? state.status : 'LOADING',
    errorMessage: isScopeSynced ? state.errorMessage : null,
    isToday,
    isAdjusting,
    feedback,
    reloadTiming: loadTiming,
    extend15m: () => void adjustTiming(15),
    extend1h: () => void adjustTiming(60),
    resetTiming: () => void adjustTiming(0),
  };
}
