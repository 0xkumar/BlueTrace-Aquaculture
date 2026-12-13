"""Read-only check of public autocomplete and selected-place resolution."""
import json
from pathlib import Path
from urllib.parse import urlencode
from urllib.request import Request, urlopen

ROOT = Path(__file__).resolve().parents[2]
BASE = 'https://geocode.arcgis.com/arcgis/rest/services/World/GeocodeServer/'

def get(operation, query):
    request = Request(BASE + operation + '?' + urlencode(query), headers={'User-Agent': 'BlueTrace-place-search-check'})
    with urlopen(request, timeout=15) as response:
        data = json.loads(response.read())
        assert response.status == 200 and 'error' not in data
        return data

suggestions = get('suggest', {'f':'json','text':'Bhim','location':'81.52,16.54','maxSuggestions':5})['suggestions']
places = [item for item in suggestions if not item['isCollection']]
assert places
selected = places[0]
found = get('findAddressCandidates', {'f':'json','SingleLine':selected['text'],'magicKey':selected['magicKey'],
    'outSR':4326,'maxLocations':1,'forStorage':'false'})['candidates']
assert found and -85 <= found[0]['location']['y'] <= 85 and -180 <= found[0]['location']['x'] <= 180
result = {'query':'Bhim','suggestion_count':len(places),'suggestion_labels':[item['text'] for item in places],
    'selected_place_resolved':True,'resolved_label':found[0]['address'],'resolved_location':found[0]['location'],
    'operations':['suggest','findAddressCandidates'],'read_only':True}
(ROOT/'release/BlueTrace-1.7.94-place-service-probe.json').write_text(json.dumps(result,indent=2)+'\n')
print(json.dumps({'suggestion_count':len(places),'selected_place_resolved':True,'resolved_label':found[0]['address']}))
