# frozen_string_literal: true

require 'rails_helper'

RSpec.describe(OpenGeographies::DeserializerV1) do
  def og_stop(name, order: nil)
    {
      uuid: SecureRandom.uuid,
      slug: name.parameterize,
      name:,
      geo: { point: { lat: 33.7, lon: -84.3 } },
      order:,
    }.compact
  end

  def titles(stops)
    described_class.new(stops:).call[:stops].pluck(:title)
  end

  it 'puts stops in their Open Geographies order and numbers them from 1' do
    result = described_class.new(stops: [og_stop('C', order: 30), og_stop('A', order: 10), og_stop('B', order: 20)]).call
    expect(result[:stops].pluck(:title)).to(eq(['A', 'B', 'C']))
    expect(result[:stops].pluck(:position)).to(eq([1, 2, 3]))
    expect(result[:stops].first[:next][:title]).to(eq('B'))
  end

  it 'keeps the listed order for stops with the same order' do
    expect(titles([og_stop('First', order: 1), og_stop('Second', order: 1)])).to(eq(['First', 'Second']))
  end

  it 'puts stops without an order last, in their listed order' do
    expect(titles([og_stop('X'), og_stop('B', order: 2), og_stop('Y'), og_stop('A', order: 1)]))
      .to(eq(['A', 'B', 'X', 'Y']))
  end

  it 'gives embedded media the same fields as a natively added medium' do
    stop = og_stop('Adgateville').merge(media: [{
      uuid: 'bb4df2e7-9868-45f1-a831-9aa355fdf987',
      name: 'Adgateville Baptist - 3D Tour',
      embed_url: 'https://my.matterport.com/show/?m=eTtau15mrcK',
      content_url: 'https://iiif.example.org/resources/abc/inline',
      media_type: 'model3d',
    }])
    medium = described_class.new(stops: [stop]).call[:stops].first[:media].first
    expect(medium).to(include(
      provider: 'matterport',
      embed_id: 'eTtau15mrcK',
      video: 'eTtau15mrcK',
      embed: '//my.matterport.com/show/?m=eTtau15mrcK',
    ))
    expect(medium[:files].values.uniq).to(eq(['https://my.matterport.com/api/v2/player/models/eTtau15mrcK/thumb/']))
  end

  it 'gives each image, embed and audio item its OG uuid as id' do
    stop = og_stop('Antioch').merge(media: [
      { uuid: 'a1d6c5a2-0b8e-4f7e-9d3c-2f6b1e0c9a11', name: 'Front', thumbnail: 'https://example.org/t.jpg' },
      { uuid: 'bb4df2e7-9868-45f1-a831-9aa355fdf987', name: '3D Tour', embed_url: 'https://my.matterport.com/show/?m=eTtau15mrcK' },
      { uuid: 'e7315a7a-1b9b-4b2b-a1e0-c5d18af01fdd', name: 'Memories', media_type: 'audio', content_url: 'https://example.org/a.mp3' },
    ])
    media = described_class.new(stops: [stop]).call[:stops].first[:media]
    expect(media.pluck(:id)).to(eq([
      'a1d6c5a2-0b8e-4f7e-9d3c-2f6b1e0c9a11',
      'bb4df2e7-9868-45f1-a831-9aa355fdf987',
      'e7315a7a-1b9b-4b2b-a1e0-c5d18af01fdd',
    ]))
  end

  it "doesn't look up thumbnails for images that come with one" do
    stop = og_stop('Academy').merge(media: [{ uuid: 'y', name: 'Front', thumbnail: 'https://example.org/t.jpg' }])
    allow(OpenGeographies::MediaResolver).to(receive(:new).and_call_original)
    medium = described_class.new(stops: [stop]).call[:stops].first[:media].first
    expect(medium[:files][:mobile]).to(eq('https://example.org/t.jpg'))
    expect(OpenGeographies::MediaResolver).not_to(have_received(:new))
  end

  it 'leaves images without embed fields' do
    stop = og_stop('Academy').merge(media: [{ uuid: 'x', name: 'Front', thumbnail: 'https://example.org/t.jpg' }])
    medium = described_class.new(stops: [stop]).call[:stops].first[:media].first
    expect(medium).to(include(embed: nil, embed_id: nil))
  end

  describe 'audio' do
    def og_audio(**extra)
      {
        uuid: 'e7315a7a-1b9b-4b2b-a1e0-c5d18af01fdd',
        name: 'Antioch 1- Memories',
        content_url: 'https://iiif.example.org/resources/abc/inline',
        manifest_url: 'https://iiif.example.org/resources/abc/manifest',
        media_type: 'audio',
      }.merge(extra)
    end

    def deserialize(medium)
      described_class.new(stops: [og_stop('Antioch').merge(media: [medium])]).call[:stops].first[:media].first
    end

    it 'plays from content_url and keeps the manifest' do
      expect(deserialize(og_audio)).to(include(
        title: 'Antioch 1- Memories',
        audio: 'https://iiif.example.org/resources/abc/inline',
        manifest: 'https://iiif.example.org/resources/abc/manifest',
        embed: nil,
        video: nil,
      ))
    end

    it "doesn't treat the audio file as a picture or look one up" do
      allow(OpenGeographies::MediaResolver).to(receive(:new).and_call_original)
      expect(deserialize(og_audio)[:files].values).to(all(be_nil))
      expect(OpenGeographies::MediaResolver).not_to(have_received(:new))
    end

    it "uses OG's thumbnail as its picture when there is one" do
      expect(deserialize(og_audio(thumbnail: 'https://example.org/t.jpg'))[:files].values.uniq)
        .to(eq(['https://example.org/t.jpg']))
    end

    it "isn't flagged for missing alt text" do
      expect(deserialize(og_audio)).to(include(missing_alt_text: false))
    end
  end

  it 'shows OG images without alt text as decorative, but flags them' do
    stop = og_stop('Academy').merge(media: [
      { uuid: 'a', name: 'Front', thumbnail: 'https://example.org/a.jpg', alt_text: 'Academy Baptist from the road' },
      { uuid: 'b', name: 'Pews', thumbnail: 'https://example.org/b.jpg' },
    ])
    media = described_class.new(stops: [stop]).call[:stops].first[:media]
    expect(media[0]).to(include(alt_text: 'Academy Baptist from the road', decorative: false, missing_alt_text: false))
    expect(media[1]).to(include(alt_text: nil, decorative: true, missing_alt_text: true))
  end

  describe '#tour' do
    def image(name, **extra)
      {
        uuid: name.parameterize,
        name:,
        thumbnail: "https://example.org/#{name.parameterize}-t.jpg",
        content_url: "https://example.org/#{name.parameterize}.jpg",
      }.merge(extra)
    end

    def tour(**document)
      stops = document.delete(:stops) || [og_stop('Academy').merge(media: [image('Stop')])]
      described_class.new({ stops: }.merge(document)).tour
    end

    it "has the tour's own description and media" do
      result = tour(description: '<p>About</p>', media: [image('One', alt_text: 'A church'), image('Two')])
      expect(result[:description]).to(eq('<p>About</p>'))
      expect(result[:media].pluck(:title)).to(eq(['One', 'Two']))
      expect(result[:media].first).to(include(alt_text: 'A church', missing_alt_text: false))
      expect(result[:media].pluck(:id)).to(eq(['one', 'two']))
    end

    it 'takes the splash from the thumbnail, then featured media, then media, then stops' do
      chosen = { preview_media: image('Thumbnail'), featured_media: image('Featured'), media: [image('First')] }
      expect(tour(**chosen)[:splash]).to(eq(title: 'Thumbnail', caption: nil, url: 'https://example.org/thumbnail.jpg'))
      expect(tour(**chosen.except(:preview_media))[:splash][:title]).to(eq('Featured'))
      expect(tour(**chosen.slice(:media))[:splash][:title]).to(eq('First'))
      expect(tour[:splash][:title]).to(eq('Stop'))
    end

    it 'skips media without a picture for the splash' do
      audio = { uuid: 'a', name: 'Hymn', media_type: 'audio', content_url: 'https://example.org/hymn.mp3' }
      expect(tour(media: [audio, image('First')])[:splash][:title]).to(eq('First'))
    end

    it 'reads a single media object like a list of one' do
      expect(tour(media: image('Only'))[:media].pluck(:title)).to(eq(['Only']))
    end

    it 'is empty when Open Geographies has only stops without media' do
      expect(tour(stops: [og_stop('Academy')])).to(eq(description: nil, media: [], splash: nil))
    end
  end
end
