import { useState } from 'react';
import { loadSource, resizeSource } from '../engine/source';
import { categoryLabel, samples, sampleUrl } from '../samples';
import type { Sample } from '../samples';

export interface LabImage {
  id: string;
  title: string;
  note: string;
  src: string | File;
  thumb: string;
  filename: string;
  aspectRatio?: number;
}

export function toLabImage(sample: Sample): LabImage {
  const note = [categoryLabel[sample.category], sample.note].filter(Boolean).join(' · ');
  return {
    id: sample.id, title: sample.title, note, src: sampleUrl(sample.file), thumb: sampleUrl(sample.file),
    filename: sample.file.split('/').pop() ?? sample.file, aspectRatio: sample.aspectRatio,
  };
}

export const testImages: LabImage[] = samples.filter(sample => sample.category !== 'reference').map(toLabImage);

export async function uploadedImage(file: File): Promise<LabImage> {
  const source = await loadSource(file);
  try {
    const width = Math.min(80, source.width, Math.max(1, Math.round(100 * source.width / source.height)));
    const preview = await resizeSource(source, width, 1);
    return {
      id: source.key, src: file, title: file.name, note: 'Dit uploadede billede',
      thumb: preview.canvas.toDataURL(), filename: file.name, aspectRatio: source.width / source.height,
    };
  } finally {
    source.dispose();
  }
}

export function ImagePicker({ images, selected, onSelect, onUpload, onRemove }: {
  images: LabImage[]; selected: string; onSelect: (id: string) => void;
  onUpload: (files: File[]) => void; onRemove: (id: string) => void;
}) {
  const [missing, setMissing] = useState<string[]>([]);
  const [dragging, setDragging] = useState(false);
  return (
    <details className="panel-section" open>
      <summary>Billeder</summary>
      <div className="section-fields">
        <div className="sample-list">
          {images.map(image => (
            <div className="sample-item" key={image.id}>
              <button type="button" className="sample-button" aria-pressed={selected === image.id}
                onClick={() => onSelect(image.id)}>
                {missing.includes(image.id)
                  ? <span className="sample-missing">fil mangler</span>
                  : <img src={image.thumb} alt="" onError={() => setMissing(list => [...list, image.id])} />}
                <span><strong>{image.title}</strong><small>{image.note}</small></span>
              </button>
              {typeof image.src !== 'string' && (
                <button type="button" aria-label={`Fjern ${image.title} fra listen`} className="sample-remove"
                  onClick={() => onRemove(image.id)}>Fjern</button>
              )}
            </div>
          ))}
        </div>
        <label className="upload field" data-dragging={dragging}
          onDragOver={event => { event.preventDefault(); setDragging(true); }}
          onDragLeave={event => {
            const target = event.relatedTarget;
            if (!(target instanceof Node) || !event.currentTarget.contains(target)) setDragging(false);
          }}
          onDrop={event => {
            event.preventDefault();
            setDragging(false);
            onUpload(Array.from(event.dataTransfer.files));
          }}>
          Upload eget billede
          <input type="file" accept="image/*" multiple onChange={event => {
            onUpload(Array.from(event.currentTarget.files ?? []));
            event.currentTarget.value = '';
          }} />
          <small>Du kan også slippe billeder her.</small>
        </label>
      </div>
    </details>
  );
}
